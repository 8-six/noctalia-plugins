--!strict
-- What the plugin knows of the tailnet, from the JSON of `tailscale status` and `tailscale debug prefs`.

export type State = "missing" | "stopped_service" | "login" | "approval" | "stopped" | "starting" | "running"

-- How data gets to a device: "idle" while there is none, since only then does Tailscale look for a way.
export type Path = "direct" | "relay" | "idle"

export type Device = {
  id: string,
  name: string,
  address: string, -- the IPv4 one
  dnsName: string,
  os: string,
  isOnline: boolean,
  path: Path,
  relay: string, -- the region that is closest to it, such as "gru"
  lastSeen: number?, -- seconds
  canExit: boolean,
  takesFiles: boolean, -- those of others do not
  isExit: boolean,
  place: string?, -- of an exit node of a provider
  routes: { string }, -- the networks behind it
  received: number, -- bytes, since Tailscale started
  sent: number,
  speed: number, -- bytes a second, both ways
}

export type Prefs = {
  acceptsRoutes: boolean,
  acceptsDns: boolean,
  allowsLan: boolean, -- while an exit node is in use
  blocksIncoming: boolean,
}

export type Problem = { cause: "denied" | "dismissed" | "send" | "unknown", line: string }
export type Ping = { milliseconds: number?, relay: string?, isRunning: boolean }

export type Account = { id: string, name: string, tailnet: string, isSelected: boolean }
export type Transfer = { device: string, file: string, isSent: boolean } -- to the name of a device

export type Network = {
  state: State,
  tailnet: string,
  loginUrl: string?,
  me: Device?,
  devices: { Device }, -- without the exit nodes of a provider
  exits: { Device },
  health: { string },
  prefs: Prefs?,
  accounts: { Account },
  hidesAccounts: boolean, -- from a user who may not change Tailscale
  transfer: Transfer?, -- the last one
  received: number, -- bytes a second, of all devices
  sent: number,
  receivedHistory: { number }, -- the same over time, the newest last
  sentHistory: { number },
  busy: string?, -- the command under way
  busyValue: string?,
  problem: Problem?,
  pings: { [string]: Ping? }, -- by the id of a device
}

local STATES: { [string]: State? } = {
  NoState = "starting",
  Starting = "starting",
  NeedsLogin = "login",
  NeedsMachineAuth = "approval",
  Stopped = "stopped",
  Running = "running",
}

local CAN_TAKE = 1 -- of the TaildropTarget of a device

local DEFAULT_ROUTES: { [string]: boolean? } = { ["0.0.0.0/0"] = true, ["::/0"] = true }

local HISTORY = 40 -- samples

local M = {}

function M.empty(state: State): Network
  return {
    state = state,
    tailnet = "",
    loginUrl = nil,
    me = nil,
    devices = {},
    exits = {},
    health = {},
    prefs = nil,
    accounts = {},
    hidesAccounts = false,
    transfer = nil,
    received = 0,
    sent = 0,
    receivedHistory = {},
    sentHistory = {},
    busy = nil,
    busyValue = nil,
    problem = nil,
    pings = {},
  }
end

local function text(value: any): string
  return if type(value) == "string" then value else ""
end

local function number(value: any): number
  return if type(value) == "number" then value else 0
end

local function list(value: any): { any }
  return if type(value) == "table" then value else {}
end

-- "2026-01-31T10:20:30Z" in seconds. The year 1 stands for "never" and "now".
function M.seconds(stamp: string): number?
  local year, month, day, hour, minute, second = string.match(stamp, "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")

  if year == nil or (tonumber(year) or 0) < 1970 then
    return nil
  end

  return os.time({
    year = tonumber(year) :: number,
    month = tonumber(month) :: number,
    day = tonumber(day) :: number,
    hour = tonumber(hour) :: number,
    min = tonumber(minute) :: number,
    sec = tonumber(second) :: number,
  })
end

local function addressOf(raw: any): string
  for _, address in list(raw.TailscaleIPs) do
    if type(address) == "string" and string.match(address, "^[%d%.]+$") then
      return address
    end
  end

  return ""
end

local function pathOf(raw: any): Path
  if raw.Online ~= true or raw.Active ~= true then
    return "idle"
  end

  return if text(raw.CurAddr) ~= "" then "direct" else "relay"
end

local function placeOf(raw: any): string?
  local place = raw.Location

  if type(place) ~= "table" then
    return nil
  end

  return `{text(place.City)}, {text(place.Country)}`
end

local function routesOf(raw: any): { string }
  local routes: { string } = {}

  for _, route in list(raw.PrimaryRoutes) do
    if type(route) == "string" and not DEFAULT_ROUTES[route] then
      table.insert(routes, route)
    end
  end

  return routes
end

local function deviceOf(raw: any): Device
  local dnsName = string.gsub(text(raw.DNSName), "%.$", "")

  return {
    id = text(raw.ID),
    -- The first part of the DNS name is what the user sees and changes in the admin console. Phones all have the host
    -- name "localhost".
    name = string.match(dnsName, "^[^%.]+") or text(raw.HostName),
    address = addressOf(raw),
    dnsName = dnsName,
    os = text(raw.OS),
    isOnline = raw.Online == true,
    path = pathOf(raw),
    relay = text(raw.Relay),
    lastSeen = M.seconds(text(raw.LastSeen)),
    canExit = raw.ExitNodeOption == true,
    takesFiles = raw.TaildropTarget == CAN_TAKE,
    isExit = raw.ExitNode == true,
    place = placeOf(raw),
    routes = routesOf(raw),
    received = number(raw.RxBytes),
    sent = number(raw.TxBytes),
    speed = 0,
  }
end

local function isBefore(a: Device, b: Device): boolean
  if a.isOnline ~= b.isOnline then
    return a.isOnline
  end

  return a.name < b.name
end

local function strings(value: any): { string }
  local found: { string } = {}

  for _, item in list(value) do
    if type(item) == "string" then
      table.insert(found, item)
    end
  end

  return found
end

function M.prefs(raw: any): Prefs?
  if type(raw) ~= "table" then
    return nil
  end

  return {
    acceptsRoutes = raw.RouteAll == true,
    acceptsDns = raw.CorpDNS == true,
    allowsLan = raw.ExitNodeAllowLANAccess == true,
    blocksIncoming = raw.ShieldsUp == true,
  }
end

-- `raw` is what `tailscale switch --list --json` printed.
function M.accounts(raw: any): { Account }
  local accounts: { Account } = {}

  for _, account in list(raw) do
    if type(account) == "table" and text(account.id) ~= "" then
      local name = text(account.account)
      table.insert(accounts, {
        id = account.id,
        name = if name ~= "" then name else text(account.nickname),
        tailnet = text(account.tailnet),
        isSelected = account.selected == true,
      })
    end
  end

  return accounts
end

-- What the service knows and the status does not say.
function M.keep(network: Network, earlier: Network)
  network.prefs = network.prefs or earlier.prefs
  network.accounts, network.hidesAccounts = earlier.accounts, earlier.hidesAccounts
  network.transfer = earlier.transfer
  network.busy, network.busyValue = earlier.busy, earlier.busyValue
  network.problem, network.pings = earlier.problem, earlier.pings
end

-- `raw` is what `tailscale status --json` printed. It has no speeds: `measure` works them out.
function M.of(raw: any): Network
  local network = M.empty(STATES[text(raw.BackendState)] or "starting")
  local url = text(raw.AuthURL)
  network.loginUrl = if string.match(url, "^https://") then url else nil

  if type(raw.CurrentTailnet) == "table" then
    network.tailnet = text(raw.CurrentTailnet.Name)
  end

  if type(raw.Self) == "table" then
    network.me = deviceOf(raw.Self)
  end

  for _, peer in list(raw.Peer) do
    local device = deviceOf(peer)

    if device.place == nil then
      table.insert(network.devices, device)
    end

    if device.canExit or device.isExit then
      table.insert(network.exits, device)
    end
  end

  table.sort(network.devices, isBefore)
  table.sort(network.exits, isBefore)

  if network.state == "running" then
    network.health = strings(raw.Health)
  end

  return network
end

local function withSample(history: { number }, sample: number): { number }
  local first = math.max(1, #history + 2 - HISTORY)
  local samples = table.move(history, first, #history, 1, {} :: { number })
  table.insert(samples, sample)

  return samples
end

-- Keeps the speeds of the state before, with the counters they are from, for one that came too soon after it.
function M.carry(network: Network, earlier: Network)
  local known: { [string]: Device? } = {}

  for _, device in earlier.devices do
    known[device.id] = device
  end

  for _, device in network.devices do
    local before = known[device.id]

    if before then
      device.received, device.sent, device.speed = before.received, before.sent, before.speed
    end
  end

  network.received, network.sent = earlier.received, earlier.sent
  network.receivedHistory, network.sentHistory = earlier.receivedHistory, earlier.sentHistory
end

-- Works out the speeds from the state `seconds` earlier. A counter that went back means that Tailscale was started
-- again.
function M.measure(network: Network, earlier: Network, seconds: number)
  local known: { [string]: Device? } = {}

  for _, device in earlier.devices do
    known[device.id] = device
  end

  for _, device in network.devices do
    local before = known[device.id]

    if before then
      local received = math.max(0, device.received - before.received) / seconds
      local sent = math.max(0, device.sent - before.sent) / seconds
      device.speed = received + sent
      network.received += received
      network.sent += sent
    end
  end

  network.receivedHistory = withSample(earlier.receivedHistory, network.received)
  network.sentHistory = withSample(earlier.sentHistory, network.sent)
end

-- What the program printed on an error, as something to act on.
function M.problem(output: string): Problem
  local line = ""

  for _, said in string.split(output, "\n") do
    if string.find(said, "%S") and string.sub(said, 1, 8) ~= "Warning:" then
      line = noctalia.string.trim(said)
      break
    end
  end

  local isDenied = string.find(string.lower(output), "access denied", 1, true) ~= nil

  return { cause = if isDenied then "denied" else "unknown", line = line }
end

-- Of `tailscale ping`: "pong from nas (100.64.0.2) via DERP(gru) in 31ms".
function M.ping(output: string): Ping
  local way, time = string.match(output, "pong from .- via (%S+) in ([%d%.]+)ms")

  return {
    milliseconds = tonumber(time),
    relay = if way then string.match(way, "^DERP%((.-)%)") else nil,
    isRunning = false,
  }
end

function M.exit(network: Network): Device?
  for _, device in network.exits do
    if device.isExit then
      return device
    end
  end

  return nil
end

function M.find(network: Network, id: string?): Device?
  for _, device in network.devices do
    if device.id == id then
      return device
    end
  end

  return nil
end

-- The first `most` to show: those with the names of `pinned` in their order, online or not, and then the others.
function M.first(devices: { Device }, pinned: { string }, most: number, withOffline: boolean): { Device }
  local found: { Device } = {}

  for _, name in pinned do
    for _, device in devices do
      if device.name == string.lower(name) and not table.find(found, device) then
        table.insert(found, device)
      end
    end
  end

  for _, device in devices do
    if (device.isOnline or withOffline) and not table.find(found, device) then
      table.insert(found, device)
    end
  end

  return table.move(found, 1, math.min(most, #found), 1, {} :: { Device })
end

-- What went wrong since `earlier` that the user has to know of: the way to the internet is gone, or the login ended.
function M.loss(network: Network, earlier: Network): ("exit" | "login")?
  if earlier.state ~= "running" then
    return nil
  elseif network.state == "login" then
    return "login"
  end

  local exit, before = M.exit(network), M.exit(earlier)
  local isLost = exit ~= nil and not exit.isOnline and before ~= nil and before.id == exit.id and before.isOnline

  return if isLost then "exit" else nil
end

-- The devices whose name, address or system has these letters. All of them without any.
function M.matching(devices: { Device }, letters: string): { Device }
  local wanted = string.lower(letters)
  local found: { Device } = {}

  for _, device in devices do
    if string.find(string.lower(`{device.name} {device.address} {device.os}`), wanted, 1, true) then
      table.insert(found, device)
    end
  end

  return found
end

function M.onlineCount(devices: { Device }): number
  local count = 0

  for _, device in devices do
    count += if device.isOnline then 1 else 0
  end

  return count
end

return table.freeze(M)
