--!strict
-- [[service]] The only entry that runs the tailscale program. It asks for the state often while the panel is open and
-- seldom while it is not, and publishes what the others show.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local network = require("./lib/network.luau")
local text = require("./ui/text.luau")

local TICK_MS = 1000
local OPEN_MS, CLOSED_SECONDS = 2000, 30
local LEAST_MS = 1000 -- between two states to work out a speed from
local STATUS_MS, CHANGE_MS, PING_MS = 5000, 15000, 6000

-- The flag of `tailscale set` behind each choice.
local FLAGS: { [string]: string? } = {
  accept_routes = "--accept-routes",
  accept_dns = "--accept-dns",
  allow_lan = "--exit-node-allow-lan-access",
  block_incoming = "--shields-up",
}

local current = network.empty("starting")
local measuredAt: number? = nil -- when the counters of `current` were read
local isAsking = false
local isPanelOpen = false
local nextAt = 0
local waitsForLogin = false

local function publish()
  noctalia.state.set(keys.NETWORK, current)
end

local function warn(found: network.Network)
  local loss = network.loss(found, current)
  local exit = network.exit(found)

  if loss == nil or isPanelOpen or noctalia.getConfig("notifications") == false then
    return
  elseif loss == "exit" and exit then
    local title = noctalia.tr("problem.exit.title", { name = text.exitName(exit) })
    noctalia.notifyError(title, noctalia.tr("problem.exit.advice"))
  else
    noctalia.notifyError(noctalia.tr("blocked.login.title"), noctalia.tr("blocked.login.ended"))
  end
end

-- What the service knows and the program does not say.
local function replace(found: network.Network)
  found.prefs = found.prefs or current.prefs
  found.busy, found.busyValue = current.busy, current.busyValue
  found.problem, found.pings = current.problem, current.pings
  current = found
  publish()
end

local function onStatus(result: CommandResult)
  isAsking = false

  if result.exitCode ~= 0 or result.stdoutTruncated then
    measuredAt = nil
    local isDown = string.find(result.stderr, "tailscaled", 1, true) ~= nil
    replace(network.empty(if isDown then "stopped_service" else "starting"))
    return
  end

  local raw, err = noctalia.json.decode(result.stdout)

  if type(raw) ~= "table" then
    log.warn(`the status is not JSON: {err}`)
    return
  end

  local found = network.of(raw)
  local now = noctalia.nowMs()

  if measuredAt and now - measuredAt < LEAST_MS then
    network.carry(found, current)
  else
    if measuredAt then
      network.measure(found, current, (now - measuredAt) / 1000)
    end

    measuredAt = now
  end

  if waitsForLogin and found.loginUrl then
    waitsForLogin = false
    noctalia.runAsync({ "xdg-open", found.loginUrl })
  end

  warn(found)
  replace(found)
end

local function onPrefs(result: CommandResult)
  local raw = if result.exitCode == 0 then noctalia.json.decode(result.stdout) else nil
  current.prefs = network.prefs(raw) or current.prefs
  publish()
end

local function ask()
  nextAt = noctalia.nowMs()
    + (if isPanelOpen then OPEN_MS else (noctalia.getConfig("check_seconds") or CLOSED_SECONDS) * 1000)

  if not noctalia.commandExists("tailscale") then
    replace(network.empty("missing"))
  elseif not isAsking then
    isAsking = noctalia.runAsync({ "tailscale", "status", "--json" }, onStatus, STATUS_MS)
  end
end

local function askPrefs()
  if noctalia.commandExists("tailscale") then
    noctalia.runAsync({ "tailscale", "debug", "prefs" }, onPrefs, STATUS_MS)
  end
end

local function change(op: string, value: string?, argv: { string })
  if current.busy then
    return
  end

  current.busy, current.busyValue, current.problem = op, value, nil

  local isAccepted = noctalia.runAsync(argv, function(result)
    current.busy, current.busyValue = nil, nil

    if result.timedOut then
      current.problem = { cause = "unknown", line = "" }
    elseif result.exitCode ~= 0 then
      current.problem = network.problem(result.stderr .. result.stdout)
      log.warn(`{op} ended with {result.exitCode}`)
    end

    publish()
    askPrefs()
    ask()
  end, CHANGE_MS)

  if not isAccepted then
    current.busy, current.busyValue = nil, nil
  end

  publish()
end

local function deviceAt(address: string): network.Device?
  for _, devices in { current.devices, current.exits } do
    for _, device in devices do
      if device.address == address and address ~= "" then
        return device
      end
    end
  end

  return nil
end

local function ping(device: network.Device)
  local isAccepted = noctalia.runAsync(
    { "tailscale", "ping", "--c=1", "--timeout=4s", device.address },
    function(result)
      current.pings[device.id] = network.ping(result.stdout)
      publish()
    end,
    PING_MS
  )

  current.pings[device.id] = { milliseconds = nil, relay = nil, isRunning = isAccepted }
  publish()
end

-- The host takes a line for the shell here, so only a plain name gets into it. The parser of the list lets only digits
-- and dots into an address.
local function ssh(device: network.Device)
  local user = string.match(noctalia.getConfig("ssh_user") or "", "^[%w_][%w_%.%-]*$")

  noctalia.runInTerminal(if user then `ssh {user}@{device.address}` else `ssh {device.address}`)
end

local function login()
  -- It prints the address to open and waits for the user, for longer than the host would. The status has the address.
  waitsForLogin = noctalia.runAsync({ "tailscale", "login" })
  nextAt = noctalia.nowMs() + TICK_MS
end

local function refresh()
  askPrefs()
  ask()
end

local COMMANDS: { [string]: (() -> ())? } = {
  refresh = refresh,
  login = login,
  -- With a flag, `up` wants every other choice that is not a default repeated, so it gets none.
  up = function()
    change("up", nil, { "tailscale", "up" })
  end,
  down = function()
    change("down", nil, { "tailscale", "down" })
  end,
}

-- `address` has to be of a device on the list.
local function onDevice(op: string, address: string)
  local device = deviceAt(address)

  if op == "exit" and (device or address == "") then
    change(op, address, { "tailscale", "set", `--exit-node={address}` })
  elseif op == "ping" and device then
    ping(device)
  elseif op == "ssh" and device then
    ssh(device)
  end
end

local function onCommand(command: client.Command)
  local op, value = command.op, command.value or ""
  local run, flag = COMMANDS[op], FLAGS[op]

  if run then
    run()
  elseif flag then
    change(op, value, { "tailscale", "set", `{flag}={value == "true"}` })
  else
    onDevice(op, value)
  end
end

local function onPanel(isOpen: boolean?)
  isPanelOpen = isOpen == true

  if isPanelOpen then
    current.pings, current.problem = {}, nil
    refresh()
  end
end

function update()
  if noctalia.nowMs() >= nextAt then
    ask()
  end
end

function onResume()
  measuredAt = nil
  ask()
end

-- `noctalia msg plugin 8-six/tailscale:service all up`, `down` or `refresh`.
function onIpc(event: string)
  if event == "up" or event == "down" or event == "refresh" then
    client.send(event)
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.setUpdateInterval(TICK_MS)
noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
publish()
askPrefs()
ask()
