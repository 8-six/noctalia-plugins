--!strict
-- The shared browser: what the service publishes about it, and what the room itself counts.

local images = require("./images.luau")
local plan = require("./plan.luau")
local tailnet = require("./tailnet.luau")

export type State = "starting" | "missing" | "off" | "on"
export type Update = "available" | "downloaded"
export type Work = "up" | "down" | "update" | "fix" | "forget" | "remove"
export type Step =
  "checking"
  | "permission" -- the dialog of polkit is open
  | "pulling"
  | "preparing"
  | "waiting"
  | "publishing"
  | "closing"
export type Cause =
  "engine_missing"
  | "engine_failed"
  | "podman_root"
  | "docker_off"
  | "docker_access"
  | "denied"
  | "settings"
  | "architecture"
  | "gpu"
  | "port"
  | "download"
  | "start"
  | "tailscale"
  | "unknown"
export type Problem = { cause: Cause, line: string }

export type Person = {
  id: string,
  name: string,
  sent: number, -- bytes, since they came in
  speed: number, -- bytes a second
}

-- What polkit has to allow.
export type Fix = "docker_off" | "docker_access" | "operator" | "firewall"
export type Check = {
  name: "engine" | "gpu" | "tailscale" | "firewall" | "ports",
  isOk: boolean,
  isOptional: boolean, -- the room opens without it
  detail: string,
  fix: Fix?,
}

-- An image on this computer. `browser` is nil for one that a newer version took the name of.
export type Local = { id: string, browser: string?, usesNvidia: boolean, size: string }

-- Kept on the disk while the room is open, so that a new shell knows it.
export type Record = {
  engine: plan.EngineName,
  image: string,
  reference: string,
  imageId: string,
  usesNvidia: boolean,
  savesLogins: boolean,
  httpPort: number,
  webrtcPort: number,
  shared: string?, -- the address for others
  alone: tailnet.Reason?, -- why there is none
  aloneLine: string?, -- what Tailscale said
  isBlocked: boolean, -- the firewall may stop the video
  stamp: string, -- what the container was started with; only on the disk
}

export type Room = {
  state: State,
  isLost: boolean, -- it was open and does not answer
  image: string, -- that runs, or the one of the settings
  record: Record?, -- of an open room
  startedAt: number?, -- in seconds since 1970
  people: { Person }?, -- nil when the room does not say
  update: Update?,
  work: Work?,
  step: Step?,
  workImage: string?,
  workedAt: number, -- when it began, in milliseconds
  lines: { string }, -- of the last commands
  problem: Problem?,
  checks: { Check }?,
  isChecking: boolean,
  saved: { string }, -- the browsers with saved logins
  images: { Local },
  closesAt: number?, -- in milliseconds, while nobody is there
}

local SENT, STATE = '\nneko_webrtc_bytes_sent{session_id="', '\nneko_webrtc_connection_state{session_id="'
local ICE = ',transport="ice"'
local STARTED = "\nprocess_start_time_seconds "
local CONNECTED = 5 -- of STATE
local MAX_LINES = 80
local MINUTE_MS = 60000

local M = {}

function M.empty(state: State, image: string?): Room
  local known = images.find(image)

  return {
    state = state,
    isLost = false,
    image = if known then known.id else images.DEFAULT,
    record = nil,
    startedAt = nil,
    people = nil,
    update = nil,
    work = nil,
    step = nil,
    workImage = nil,
    workedAt = 0,
    lines = {},
    problem = nil,
    checks = nil,
    isChecking = false,
    saved = {},
    images = {},
    closesAt = nil,
  }
end

-- `raw` comes from the disk, where anyone can edit it. nil when no room is open.
function M.of(raw: any): Room?
  if type(raw) ~= "table" or type(raw.stamp) ~= "string" or images.find(raw.image) == nil then
    return nil
  elseif raw.engine ~= "podman" and raw.engine ~= "docker" or type(raw.httpPort) ~= "number" then
    return nil
  end

  local found = M.empty("on", raw.image)
  local record: Record = table.clone(raw)
  record.stamp = "" -- has the environment, which is not for every plugin to read
  found.record = record

  return found
end

-- The address on this computer.
function M.localUrl(record: Record): string
  return `http://localhost:{record.httpPort}`
end

-- Calls back with the session and the number of each line that starts with `start`. The host counts each step of a
-- pattern, and there are many lines about other things.
local function each(metrics: string, start: string, onLine: (id: string, value: number, labels: string) -> ())
  local at = string.find(metrics, start, 1, true)

  while at do
    local last = (string.find(metrics, "\n", at + 1, true) or 0) - 1
    local id, labels, value = string.match(string.sub(metrics, at + #start, last), '^([^"]+)"([^}]*)} (%S+)$')
    local number = tonumber(value)

    if id and labels and number then
      onLine(id, number, labels)
    end

    at = if last > 0 then string.find(metrics, start, last, true) else nil
  end
end

-- Reads the numbers of the room, in the format of Prometheus. False when they are not of Neko.
function M.count(room: Room, metrics: string): boolean
  local people: { Person } = {}
  local sent: { [string]: number } = {}

  if not string.find(metrics, "\nneko_", 1, true) then
    return false
  end

  each(metrics, SENT, function(id, bytes, labels)
    if labels == ICE then
      sent[id] = bytes
    end
  end)

  each(metrics, STATE, function(id, state)
    if state == CONNECTED then
      -- Neko puts a random word behind the name that somebody chose.
      local name = string.match(id, "^(.+)%-[^%-]+$") or id
      table.insert(people, { id = id, name = name, sent = sent[id] or 0, speed = 0 })
    end
  end)

  table.sort(people, function(a, b)
    return string.lower(a.id) < string.lower(b.id)
  end)

  room.people = people

  local _, started = string.find(metrics, STARTED, 1, true)
  room.startedAt = if started then tonumber(string.match(metrics, "^%S+", started + 1)) else nil

  return true
end

-- Works out the speeds from the same people `seconds` earlier.
function M.measure(room: Room, earlier: Room, seconds: number)
  local known: { [string]: Person? } = {}

  for _, person in earlier.people or {} do
    known[person.id] = person
  end

  for _, person in room.people or {} do
    local before = known[person.id]

    if before and seconds > 0 then
      person.speed = math.max(0, person.sent - before.sent) / seconds
    end
  end
end

-- When the room closes by itself. nil while somebody is there, or when nobody knows. `emptySince` is of the first time
-- that nobody was.
function M.closesAt(room: Room, emptySince: number, minutes: number): number?
  local people = room.people

  return if people and #people == 0 and minutes > 0 then emptySince + minutes * MINUTE_MS else nil
end

-- The names that were not there before. Somebody who connects again is not new.
function M.arrived(room: Room, earlier: Room): { string }
  local names: { [string]: boolean } = {}
  local found: { string } = {}

  for _, person in earlier.people or {} do
    names[person.name] = true
  end

  for _, person in room.people or {} do
    if not names[person.name] then
      names[person.name] = true
      table.insert(found, person.name)
    end
  end

  return found
end

-- One more line of a command, as a terminal would show it.
function M.append(room: Room, raw: string)
  local line = string.gsub(string.gsub(raw, "\27%[[%d;?]*%a", ""), "%c", "")
  line = string.gsub(line, `({string.rep("%x", 12)})%x+`, "%1") -- the start of a digest is enough

  if string.find(line, "%S") then
    table.insert(room.lines, line)
  end

  if #room.lines > MAX_LINES then
    table.remove(room.lines, 1)
  end
end

-- The words to send. `template` has {link} and {password} in it; nil when it asks for a password that is not known.
function M.invitation(template: string, link: string, password: string?): string?
  if password == nil and string.find(template, "{password}", 1, true) then
    return nil
  end

  local values: { [string]: string } = { link = link, password = password or "" }

  return (string.gsub(template, "{(%a+)}", values))
end

-- What stands for a name in a circle: "ana-lima" is AL, "bia" is BI and "guest-02" is G02.
function M.initials(name: string): string
  local letter, digits = string.match(name, "^(%a).-(%d%d?)$")

  if letter and digits then
    return string.upper(letter .. digits)
  end

  local first, second = string.match(name, "^(%w)%w*[^%w]+(%w)")

  return string.upper(if first and second then first .. second else string.sub(name, 1, 2))
end

return table.freeze(M)
