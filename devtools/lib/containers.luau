--!strict
-- The containers of Podman and Docker, from what both print.

export type Container = {
  engine: string,
  id: string,
  name: string,
  image: string,
  state: string, -- "running", "exited", "created", "paused" and others
  since: number?, -- when it got into this state, in milliseconds
  code: number?, -- with which it ended
  ports: { number }, -- of this computer
  cpu: string?,
  memory: string?,
}
export type Containers = { engines: { string }, list: { Container }, problem: string? } -- why an engine does not answer
export type Group = "all" | "running" | "stopped"

local SECOND = 1000
local UNITS: { [string]: number? } =
  { second = 1, minute = 60, hour = 3600, day = 86400, week = 604800, month = 2592000, year = 31536000 }
local MOST_PORTS = 100 -- of a range
local ESCAPES = "\27%[[%d;?]*%a"

local M = { GROUPS = table.freeze({ "all", "running", "stopped" } :: { Group }) }

-- Without the registry that both engines take when none is given.
function M.shortImage(image: string): string
  return (string.gsub(string.gsub(image, "^docker%.io/", ""), "^library/", ""))
end

-- "Up 3 days", "Up About an hour" or "Exited (1) 2 weeks ago", in seconds.
local function age(status: string): number?
  local count, unit = string.match(status, "(%d+) (%l+)")
  unit = unit or string.match(status, "[Aa]bout an? (%l+)") or string.match(status, "[Ll]ess than a (%l+)")
  local seconds = UNITS[(string.gsub(unit or "", "s$", ""))]

  return if seconds then seconds * (tonumber(count) or 1) else nil
end

-- `0.0.0.0:5432->5432/tcp, [::]:5432->5432/tcp, 0.0.0.0:9000-9001->9000-9001/tcp`
local function portsOf(text: string): { number }
  local ports: { number } = {}

  for first, last in string.gmatch(text, ":(%d+)%-?(%d*)%->") do
    local from = tonumber(first) or 0

    for port = from, math.min(tonumber(last) or from, from + MOST_PORTS) do
      if not table.find(ports, port) then
        table.insert(ports, port)
      end
    end
  end

  table.sort(ports)

  return ports
end

local function container(line: string, now: number): Container?
  local parts = string.split(line, "\t")

  if #parts < 6 then
    return nil
  end

  local status = parts[6]
  local seconds = age(status)

  return {
    engine = parts[1],
    id = parts[2],
    name = parts[3],
    image = M.shortImage(parts[4]),
    state = string.lower(parts[5]),
    since = if seconds then now - seconds * SECOND else nil,
    code = tonumber(string.match(status, "^Exited %((%d+)%)")),
    ports = portsOf(parts[7] or ""),
  }
end

local function isBefore(one: Container, other: Container): boolean
  if (one.state == "running") ~= (other.state == "running") then
    return one.state == "running"
  end

  return one.name < other.name
end

-- From lines that start with "engine", "container" or "problem".
function M.read(output: string, now: number): Containers
  local all: Containers = { engines = {}, list = {} }

  for line in string.gmatch(output, "[^\n]+") do
    local kind, rest = string.match(line, "^(%l+) (.+)$")

    if rest == nil then
      continue
    elseif kind == "engine" then
      table.insert(all.engines, rest)
    elseif kind == "problem" then
      all.problem = rest
    elseif kind == "container" then
      table.insert(all.list, container(rest, now) :: any)
    end
  end

  table.sort(all.list, isBefore)

  return all
end

-- Adds what each uses, from lines of its engine, its name, the share of a processor and the memory.
function M.addUse(all: Containers, output: string)
  local uses: { [string]: { string } } = {}

  for engine, name, cpu, memory in string.gmatch(output, "([^\t\n]+)\t([^\t\n]+)\t([^\t\n]+)\t([^\t\n/]+)") do
    uses[`{engine} {name}`] = { cpu or "", noctalia.string.trim(memory or "") }
  end

  for _, own in all.list do
    local use = uses[`{own.engine} {own.name}`]
    own.cpu, own.memory = if use then use[1] else nil, if use then use[2] else nil
  end
end

function M.find(all: Containers?, id: string?): Container?
  for _, own in if all then all.list else {} do
    if own.id == id then
      return own
    end
  end

  return nil
end

function M.isIn(own: Container, group: Group, filter: string): boolean
  if group ~= "all" and (group == "running") ~= (own.state == "running") then
    return false
  end

  return string.find(string.lower(`{own.name} {own.image}`), string.lower(filter), 1, true) ~= nil
end

-- The names of the running ones by the ports they hold.
function M.byPort(all: Containers?): { [number]: string }
  local names: { [number]: string } = {}

  for _, own in if all then all.list else {} do
    for _, port in if own.state == "running" then own.ports else {} do
      names[port] = own.name
    end
  end

  return names
end

-- A log without colors, and without what a terminal would write over.
function M.log(output: string): string
  local lines = string.split((string.gsub(output, ESCAPES, "")), "\n")

  for i, line in lines do
    lines[i] = string.gsub(string.gsub(string.gsub(line, "\r+$", ""), "^.*\r", ""), "%c", " ")
  end

  return table.concat(lines, "\n")
end

return table.freeze(M)
