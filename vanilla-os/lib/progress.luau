--!strict
-- How an update goes, from what the commands print and from ABRoot's log. The commands draw progress bars also into a
-- file, one after the other, so only the last of each counts.

export type Line = { time: string?, text: string }

-- What is known so far: ABRoot names a layer when its download starts.
export type Download = { bytes: number, total: number, layers: number, ended: number }

export type Copy = { files: number, total: number }

export type System = {
  step: number, -- of STEPS
  seconds: { number }, -- that the steps before it took, or all of them after the end
  startedAt: number?, -- of the step, in seconds of the day; nil after the end
  download: Download?,
  copy: Copy?,
  activity: string?, -- what it works on now
  lines: { Line },
}

local DAY = 86400
local MAX_LINES = 80
local LOG_LINE = "^%d+%-%d+%-%d+ %d+ (%d%d:%d%d:%d%d): (.*)$"
local ERRORS = {
  "^%s*[Ee]rror%f[%W]",
  "^%s*ERR",
  "^E: ",
  "^Err:",
  "^W: Failed",
  "^Problem",
  "^>>> ",
  "^no known ",
  ":err%(",
  "[Cc]ould not ",
  "[Uu]nable to ",
  "[Ff]ailed to ",
}
local HEADING = "==> ([^\n]-) <==\n"
local LAYER = "^(%x+) %[([%d.]+) ?(%a*)/([%d.]+) ?(%a+)%]"
local SYNC = "^Syncing <?(%S+)%s+(%d+)/(%d+)"
local UNITS: { [string]: number } = { b = 1, kb = 1e3, mb = 1e6, gb = 1e9, tb = 1e12 }

-- The last of ABRoot's own stages that belongs to each step.
local LAST_STAGES = { 2, 3, 5, math.huge }

local M = { STEPS = table.freeze({ "prepare", "download", "write", "finish" }) }

-- What `tail --verbose` prints of several files, by path. The first line of each may be cut.
function M.byPath(output: string): { [string]: string? }
  local contents: { [string]: string? } = {}
  local at, last, path = string.find(output, HEADING)

  while at and last and path do
    local nextAt, nextLast, nextPath = string.find(output, HEADING, last + 1)
    contents[path] = string.sub(output, last + 1, (nextAt or 0) - 1)
    at, last, path = nextAt, nextLast, nextPath
  end

  return contents
end

-- Lines as a terminal shows them in the end: without colors, and after a return only what replaced the line.
function M.clean(output: string): { string }
  local lines: { string } = {}

  for raw in string.gmatch(output, "[^\n]+") do
    local shown = ""

    for part in string.gmatch((string.gsub(raw, "\27%[[%d;?]*%a", "")), "[^\r]+") do
      if string.find(part, "%S") then
        shown = part
      end
    end

    shown = string.gsub(string.gsub(shown, "%c", ""), "%s+$", "")

    if shown ~= "" then
      table.insert(lines, shown)
    end
  end

  return lines
end

-- Whether a log of ABRoot is of an update, and not of a check.
function M.hasStages(log: string): boolean
  return string.find(log, "%[Stage %d+%]") ~= nil
end

function M.last(lines: { string }, count: number): { string }
  return table.move(lines, math.max(1, #lines - count + 1), #lines, 1, {})
end

local function bytes(amount: string, unit: string): number
  return (tonumber(amount) or 0) * (UNITS[string.lower(unit)] or 1)
end

local function download(lines: { string }): Download?
  local layers: { [string]: { bytes: number, total: number } } = {}
  local result: Download = { bytes = 0, total = 0, layers = 0, ended = 0 }

  for _, line in lines do
    local id, done, doneUnit, total, totalUnit = string.match(line, LAYER)

    if id and done and doneUnit and total and totalUnit then
      layers[id] = { bytes = bytes(done, doneUnit), total = bytes(total, totalUnit) }
    end
  end

  for _, layer in layers do
    result.bytes += layer.bytes
    result.total += layer.total
    result.layers += 1
    result.ended += if layer.bytes >= layer.total then 1 else 0
  end

  return if result.layers > 0 then result else nil
end

local function copy(lines: { string }): (Copy?, string?)
  for i = #lines, 1, -1 do
    local path, files, total = string.match(lines[i], SYNC)

    if path then
      return { files = tonumber(files) or 0, total = tonumber(total) or 0 }, path
    end
  end

  return nil, nil
end

-- What the bars say last, which ABRoot's log leaves out: for a download it has a single line.
local function bars(lines: { string }): { Line }
  local places: { [string]: number } = {}
  local found: { Line } = {}

  for _, line in lines do
    local words = string.match(line, "^%x+ %[[^%]]+%]") or string.match(line, "^Syncing .-%d+/%d+")
    local id = if words then string.match(words, "^%x+ ") or "Syncing" else nil

    if words and id then
      places[id] = places[id] or #found + 1
      found[places[id]] = { time = nil, text = string.gsub(words, "%s+", " ") }
    end
  end

  return found
end

local function secondsOfDay(time: string): number
  local hours, minutes, seconds = string.match(time, "(%d+):(%d+):(%d+)")

  return (tonumber(hours) or 0) * 3600 + (tonumber(minutes) or 0) * 60 + (tonumber(seconds) or 0)
end

local function stepOf(stage: number): number
  for step, last in LAST_STAGES do
    if stage <= last then
      return step
    end
  end

  return #LAST_STAGES
end

-- The last operation in a log, and when each of its steps started. nil when the log has none.
local function operation(content: string): ({ Line }?, { number })
  local lines: { Line }? = nil
  local starts: { number } = {}

  for _, raw in M.clean(content) do
    local time, words = string.match(raw, LOG_LINE)
    local stage = if words then tonumber(string.match(words, "^%[Stage (%d+)%]")) else nil

    if stage == 0 or (stage and lines == nil) then
      lines, starts = {}, {}
    end

    if stage and time then
      for step = #starts + 1, stepOf(stage) do
        starts[step] = secondsOfDay(time)
      end
    end

    if lines and time and words then
      table.insert(lines, { time = time, text = words })
    end
  end

  return lines, starts
end

-- `output` is of the command, and empty for an update that VSO started. `log` is ABRoot's.
function M.system(output: string, log: string, isRunning: boolean): System?
  local lines, starts = operation(log)
  local printed = M.clean(output)

  if lines == nil then
    return nil
  end

  local step = #starts
  local seconds: { number } = {}

  for i = 2, step do
    seconds[i - 1] = (starts[i] - starts[i - 1]) % DAY
  end

  if not isRunning then
    seconds[step] = (secondsOfDay(lines[#lines].time or "") - starts[step]) % DAY
  end

  local copied, path = copy(printed)

  if isRunning and (step == 2 or step == 3) then
    local now = bars(printed)
    table.move(now, 1, #now, #lines + 1, lines)
  end

  return {
    step = step,
    seconds = seconds,
    startedAt = if isRunning then starts[step] else nil,
    download = if step == 2 then download(printed) else nil,
    copy = if step == 3 then copied else nil,
    activity = if step == 3 then path else nil,
    lines = table.move(lines, math.max(1, #lines - MAX_LINES + 1), #lines, 1, {}),
  }
end

-- The seconds between two times of the day, `now` as "15:04:05".
function M.since(startedAt: number, now: string): number
  return (secondsOfDay(now) - startedAt) % DAY
end

-- From 0 to 1, of the step under way. nil when nothing tells.
function M.share(system: System): number?
  if system.download then
    return system.download.bytes / math.max(1, system.download.total)
  elseif system.copy then
    return math.min(1, system.copy.files / math.max(1, system.copy.total))
  end

  return nil
end

-- The app of the last line that `flatpak update` printed about one, and how many there were.
function M.app(lines: { string }): (string?, number)
  local id: string? = nil
  local count = 0

  for _, line in lines do
    local ref = string.match(line, "^Updating (%S+/%S+)")

    if ref then
      id = string.match(ref, "^app/([^/]+)") or string.match(ref, "^runtime/([^/]+)") or string.match(ref, "^([^/]+)")
      count += 1
    end
  end

  return id, count
end

-- The marks of ABRoot, Flatpak and the package managers.
function M.isError(line: string): boolean
  for _, mark in ERRORS do
    if string.find(line, mark) then
      return true
    end
  end

  return false
end

return table.freeze(M)
