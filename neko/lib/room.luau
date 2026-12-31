--!strict
-- The shared browser, from what neko wrote about it, what its commands print and what the room itself counts.

local images = require("./images.luau")

export type State = "starting" | "missing" | "off" | "on"
export type Update = "available" | "downloaded"
export type Work = "up" | "down" | "update"
export type Cause =
  "podman"
  | "locked"
  | "port"
  | "conf"
  | "architecture"
  | "start"
  | "download"
  | "tailscale"
  | "unknown"

export type Person = {
  id: string,
  name: string,
  sent: number, -- bytes, since they came in
  speed: number, -- bytes a second
}

export type Check = { name: string, isOk: boolean, isOptional: boolean, detail: string }
export type Diagnosis = { checks: { Check }, fix: string? } -- `fix` is a command that only root can run

export type Room = {
  state: State,
  isLost: boolean, -- it was open and does not answer
  image: string, -- that runs, or the one of neko.conf
  usesNvidia: boolean,
  urls: { string }, -- the one for others first, and this computer's last
  notes: { string }, -- of neko, in English
  startedAt: number?, -- in seconds since 1970
  people: { Person }?, -- nil when the room does not say
  update: Update?,
  work: Work?,
  workImage: string?,
  workedAt: number, -- when it began, in milliseconds
  lines: { string }, -- of the last command
  problem: { cause: Cause, line: string }?,
  diagnosis: Diagnosis?,
  isDiagnosing: boolean,
}

-- What neko says, the most telling first.
local CAUSES: { { mark: string, cause: Cause } } = {
  { mark = "not installed: podman", cause = "podman" },
  { mark = "rootless Podman", cause = "podman" },
  { mark = "another neko command", cause = "locked" },
  { mark = "already uses this port", cause = "port" },
  { mark = "address already in use", cause = "port" },
  { mark = "Tailscale Funnel", cause = "port" },
  { mark = "no image for", cause = "architecture" },
  { mark = "neko.conf", cause = "conf" },
  { mark = "podman pull", cause = "download" },
  { mark = "did not answer in time", cause = "start" },
  { mark = "stopped while starting", cause = "start" },
  { mark = "tailscale", cause = "tailscale" },
  { mark = "tailnet", cause = "tailscale" },
}

-- What `neko doctor` checks. Without the optional ones the room still opens.
local CHECKS: { [string]: "needed" | "optional" | nil } = {
  Podman = "needed",
  ["neko.conf"] = "needed",
  NVIDIA = "optional",
  Tailscale = "optional",
  Ports = "needed",
}

local CONNECTED = 5 -- of neko_webrtc_connection_state
local MAX_LINES = 80

local M = {}

function M.empty(state: State, image: string?): Room
  local known = images.find(image)

  return {
    state = state,
    isLost = false,
    image = if known then known.id else images.DEFAULT,
    usesNvidia = false,
    urls = {},
    notes = {},
    startedAt = nil,
    people = nil,
    update = nil,
    work = nil,
    workImage = nil,
    workedAt = 0,
    lines = {},
    problem = nil,
    diagnosis = nil,
    isDiagnosing = false,
  }
end

local function strings(value: any): { string }
  local found: { string } = {}

  if type(value) == "table" then
    for _, item in value :: { any } do
      if type(item) == "string" then
        table.insert(found, item)
      end
    end
  end

  return found
end

-- `raw` is the file that `neko up` leaves and `neko down` deletes. nil when it has no room, as after a failed start.
function M.of(raw: any): Room?
  if type(raw) ~= "table" or type(raw.image) ~= "string" then
    return nil
  end

  local urls: { string } = {}

  for _, url in strings(raw.urls) do
    if string.find(url, "^https?://[%w%.%-]+:%d+$") then
      table.insert(urls, url)
    end
  end

  if #urls == 0 then
    return nil
  end

  local id = string.match(raw.image, "/([%w%-]+):[^/]*$") or ""
  local found = M.empty("on", (string.gsub(id, "^nvidia%-", "")))
  found.usesNvidia = raw.uses_nvidia == true
  found.urls, found.notes = urls, strings(raw.notes)

  return found
end

-- The address for others. nil when only this computer can open the room.
function M.shared(room: Room): string?
  local first = room.urls[1]

  return if first and string.find(first, "^https://") then first else nil
end

-- Reads the numbers of the room, in the format of Prometheus. False when they are not of Neko.
function M.count(room: Room, metrics: string): boolean
  local people: { Person } = {}
  local sent: { [string]: number } = {}

  for id, bytes in string.gmatch(metrics, 'neko_webrtc_bytes_sent{session_id="([^"]+)",transport="ice"} (%S+)') do
    sent[id] = tonumber(bytes) or 0
  end

  for id, state in string.gmatch(metrics, 'neko_webrtc_connection_state{session_id="([^"]+)"} (%S+)') do
    if tonumber(state) == CONNECTED then
      -- Neko puts a random word behind the name that somebody chose.
      local name = string.match(id, "^(.+)%-[^%-]+$") or id
      table.insert(people, { id = id, name = name, sent = sent[id] or 0, speed = 0 })
    end
  end

  if not string.find(metrics, "\nneko_", 1, true) then
    return false
  end

  table.sort(people, function(a, b)
    return string.lower(a.id) < string.lower(b.id)
  end)

  room.people = people
  room.startedAt = tonumber(string.match(metrics, "\nprocess_start_time_seconds (%S+)"))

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

-- From what `neko status` printed.
function M.update(output: string): Update?
  local words = string.match(output, "\nUpdate: ([^\n]*)") or ""

  if string.find(words, "^available") then
    return "available"
  end

  return if string.find(words, "^downloaded") then "downloaded" else nil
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

-- What ended a command, from the line that neko prints last.
function M.problem(lines: { string }): { cause: Cause, line: string }
  local line = ""

  for _, candidate in lines do
    line = string.match(candidate, "^neko: (.*)$") or line
  end

  if line == "" then
    line = lines[#lines] or ""
  end

  for _, known in CAUSES do
    if string.find(line, known.mark, 1, true) then
      return { cause = known.cause, line = line }
    end
  end

  return { cause = "unknown", line = line }
end

-- From what `neko doctor` printed: a check in each line, and what only root can do after an empty one.
function M.diagnosis(output: string): Diagnosis
  local checks: { Check } = {}

  for line in string.gmatch((string.match(output, "^(.-)\n\n") or output), "[^\n]+") do
    local name, words = string.match(line, "^(%S+)%s+(.*)$")
    local kind = if name then CHECKS[name] else nil
    local last = checks[#checks]

    if name and words and kind then
      local isOk = words == "ok"
      table.insert(checks, {
        name = name,
        isOk = isOk,
        isOptional = kind == "optional",
        detail = if isOk then "" else words,
      })
    elseif last then
      last.detail ..= ` {line}`
    end
  end

  return { checks = checks, fix = string.match(output, "\n  (pkexec ufw [^\n]+)") }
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
