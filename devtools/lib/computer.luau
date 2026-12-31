--!strict
-- What this computer has open: its ports, its connections and its ways to the network, from what `ss` and `ip` print.

export type Port = {
  number: number,
  protocol: string, -- "tcp" or "udp"
  isReachable: boolean, -- from other computers, as far as no firewall is between
  program: string, -- "" when it is of another user
  pid: string,
  detail: string, -- its project, as far as one can tell
}
export type Remote = { address: string, count: number }
export type Talker = { program: string, count: number, remotes: { Remote } }
export type Interface = { name: string, address: string, speed: number?, isMain: boolean } -- in Mb/s
export type Computer = {
  ports: { Port },
  talkers: { Talker },
  count: number, -- of the connections
  interfaces: { Interface },
  gateway: string?,
  servers: { string }, -- that answer for names
}

local MOST_REMOTES = 40
local INTERPRETERS = { "python", "node", "ruby", "perl", "php", "java", "deno", "bun", "sh", "bash" }

local M = {}

-- `127.0.0.1:80`, `[::1]:80`, `*:80` or `127.0.0.53%lo:53`.
local function place(text: string): (string, number)
  local address, port = string.match(text, "^(.*):(%d+)$")
  local own = string.gsub(string.gsub(address or "", "^%[(.*)%]", "%1"), "%%.*$", "")

  return (string.gsub(own, "^::ffff:", "")), tonumber(port) or 0
end

local function isLocal(address: string): boolean
  return address == "::1" or string.find(address, "^127%.") ~= nil
end

local function programOf(line: string): (string, string)
  local name, pid = string.match(line, 'users:%(%("([^"]*)",pid=(%d+)')

  return name or "", pid or ""
end

-- One line of `ss -Htulnp`. The same port of the same program over IPv4 and IPv6 is one.
local function addPort(ports: { Port }, line: string)
  local protocol, own = string.match(line, "^(%l+)%s+%S+%s+%d+%s+%d+%s+(%S+)")

  if protocol == nil or own == nil then
    return
  end

  local address, number = place(own)
  local program, pid = programOf(line)

  for _, port in ports do
    if port.number == number and port.protocol == protocol and port.pid == pid then
      port.isReachable = port.isReachable or not isLocal(address)
      return
    end
  end

  table.insert(ports, {
    number = number,
    protocol = protocol,
    isReachable = not isLocal(address),
    program = program,
    pid = pid,
    detail = "",
  })
end

-- One line of `ss -Htnp state established`. What stays inside this computer is left out.
local function addTalk(talkers: { [string]: { [string]: number? }? }, line: string)
  local remote = string.match(line, "^%d+%s+%d+%s+%S+%s+(%S+)")
  local address = if remote then place(remote) else ""

  if remote == nil or address == "" or isLocal(address) then
    return
  end

  local program = programOf(line)
  local own: { [string]: number? } = talkers[program] or {}
  own[remote] = (own[remote] or 0) + 1
  talkers[program] = own
end

local function sorted(talkers: { [string]: { [string]: number? }? }): ({ Talker }, number)
  local list: { Talker } = {}
  local total = 0

  for program, remotes in talkers :: any do
    local own: Talker = { program = program, count = 0, remotes = {} }

    for address, count in remotes do
      own.count += count
      table.insert(own.remotes, { address = address, count = count })
    end

    table.sort(own.remotes, function(one: Remote, other: Remote)
      return if one.count == other.count then one.address < other.address else one.count > other.count
    end)

    for i = #own.remotes, MOST_REMOTES + 1, -1 do
      table.remove(own.remotes, i)
    end

    total += own.count
    table.insert(list, own)
  end

  table.sort(list, function(one: Talker, other: Talker)
    return if one.count == other.count then one.program < other.program else one.count > other.count
  end)

  return list, total
end

-- What tells one `node` from another: the module it runs, its folder, or its script. The command itself may hold a
-- password, so it goes no further than here.
local function detailOf(program: string, folder: string, command: string, home: string): string
  local isInterpreter = false

  for _, name in INTERPRETERS do
    isInterpreter = isInterpreter or string.find(program, `^{name}[%d%.]*$`) ~= nil
  end

  local module = if isInterpreter then string.match(command, " %-m ([%w_%.]+)") else nil
  local name = string.match(folder, "([^/]+)$")

  if module then
    return module
  elseif name and folder ~= home then
    return name
  end

  local script = if isInterpreter then string.match(command, "^%S+ ([^%-%s]%S*)") else nil

  return string.match(script or "", "([%w_%.%-]+%.%l+)$") or ""
end

local function addInterfaces(list: { Interface }, value: any, speeds: { [string]: number? }, main: string?)
  for _, own in if type(value) == "table" then value else {} do
    for _, info in if type(own.addr_info) == "table" then own.addr_info else {} do
      if info.family == "inet" and own.ifname ~= "lo" then
        table.insert(list, {
          name = tostring(own.ifname),
          address = tostring(info["local"]),
          speed = speeds[tostring(own.ifname)],
          isMain = own.ifname == main,
        })
      end
    end
  end

  table.sort(list, function(one: Interface, other: Interface)
    return if one.isMain == other.isMain then one.name < other.name else one.isMain
  end)
end

local function firstRoute(value: any): any
  return if type(value) == "table" and type(value[1]) == "table" then value[1] else {}
end

type Reading = {
  ports: { Port },
  talkers: { [string]: { [string]: number? }? },
  details: { [string]: string? }, -- by the pid
  speeds: { [string]: number? },
  servers: { string },
  addresses: any,
  route: any,
}

local READERS: { [string]: (Reading, string) -> () } = {
  listen = function(own, rest)
    addPort(own.ports, rest)
  end,
  open = function(own, rest)
    addTalk(own.talkers, rest)
  end,
  program = function(own, rest)
    local pid, folder, command = string.match(rest, "^(%d+) ([^\t]*)\t(.*)$")

    if pid and folder and command then
      own.details[pid] = `{folder}\t{command}`
    end
  end,
  speed = function(own, rest)
    local name, speed = string.match(rest, "^(%S+) (%d+)$")

    if name then
      own.speeds[name] = tonumber(speed)
    end
  end,
  server = function(own, rest)
    if not table.find(own.servers, rest) then
      table.insert(own.servers, rest)
    end
  end,
  addresses = function(own, rest)
    own.addresses = noctalia.json.decode(rest)
  end,
  route = function(own, rest)
    own.route = firstRoute(noctalia.json.decode(rest))
  end,
}

-- From lines that begin with what they are.
function M.read(output: string, home: string): Computer
  local own: Reading = {
    ports = {},
    talkers = {},
    details = {},
    speeds = {},
    servers = {},
    addresses = {},
    route = {},
  }

  for line in string.gmatch(output, "[^\n]+") do
    local kind, rest = string.match(line, "^(%l+) (.*)$")

    if kind and rest and READERS[kind] then
      READERS[kind](own, rest)
    end
  end

  for _, port in own.ports do
    local folder, command = string.match(own.details[port.pid] or "", "^([^\t]*)\t(.*)$")
    port.detail = if folder and command then detailOf(port.program, folder, command, home) else ""
  end

  table.sort(own.ports, function(one: Port, other: Port)
    return if one.protocol == other.protocol then one.number < other.number else one.protocol < other.protocol
  end)

  local interfaces: { Interface } = {}
  addInterfaces(interfaces, own.addresses, own.speeds, own.route.dev)
  local talkers, count = sorted(own.talkers)

  return {
    ports = own.ports,
    talkers = talkers,
    count = count,
    interfaces = interfaces,
    gateway = if type(own.route.gateway) == "string" then own.route.gateway else nil,
    servers = own.servers,
  }
end

return table.freeze(M)
