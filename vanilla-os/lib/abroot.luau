--!strict
-- Reads what ABRoot and VSO print and write. The commands run with LC_ALL=C, so the text is English.

local snapshot = require("./snapshot.luau")

local ERROR_MARK = "ERROR"
local UPDATE_MARK = "There is an update for your system"
local NO_UPDATE_MARK = "No update available"
local ROOT_LABEL = "^vos%-(%a)$"
local TIMESTAMP = "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)"

local M = { SCHEDULES = table.freeze({ "never", "daily", "weekly", "monthly" }) }

local function plain(output: string): string
  return (string.gsub(output, "\27%[[%d;]*m", ""))
end

local function contains(text: string, wanted: string): boolean
  return string.find(text, wanted, 1, true) ~= nil
end

-- Seconds since 1970. ABRoot writes an RFC 3339 time, in UTC or with an offset.
function M.unixTime(timestamp: string): number?
  local year, month, day, hour, minute, second = string.match(timestamp, TIMESTAMP)

  if year == nil then
    return nil
  end

  local seconds = os.time({
    year = tonumber(year) :: number,
    month = tonumber(month) :: number,
    day = tonumber(day) :: number,
    hour = tonumber(hour) :: number,
    min = tonumber(minute) :: number,
    sec = tonumber(second) :: number,
  })
  local sign, offsetHours, offsetMinutes = string.match(timestamp, "([+-])(%d%d):(%d%d)$")

  if sign == nil then
    return seconds
  end

  local offset = (tonumber(offsetHours) or 0) * 3600 + (tonumber(offsetMinutes) or 0) * 60

  return if sign == "+" then seconds - offset else seconds + offset
end

-- From the decoded answer of `abroot status --json`.
function M.version(status: any): snapshot.Version?
  if type(status) ~= "table" or type(status.abimage) ~= "table" then
    return nil
  end

  local image = status.abimage
  local label = tostring(status.present)

  return {
    root = string.upper(string.match(label, ROOT_LABEL) or label),
    digest = tostring(image.digest or ""),
    installedAt = M.unixTime(tostring(image.timestamp)),
  }
end

local function strings(value: any): { string }
  local list: { string } = {}

  if type(value) == "table" then
    for _, entry in value do
      table.insert(list, tostring(entry))
    end
  end

  return list
end

-- From the same answer, with the kernel that runs.
function M.system(status: any, kernel: string): snapshot.System
  return {
    kernel = kernel,
    arguments = string.match(tostring(status.kargs or ""), "^%s*(.-)%s*$") or "",
    added = strings(status.pkgsAdd),
    removed = strings(status.pkgsRm),
    pending = strings(status.pkgsUnstg),
  }
end

-- Whether `abroot upgrade --check-only` found an update; nil when the check itself failed. The exit
-- code is 1 both without an update and after an error, so the text decides.
function M.hasUpdate(exitCode: number, output: string): boolean?
  local text = plain(output)

  if contains(text, UPDATE_MARK) then
    return true
  elseif contains(text, ERROR_MARK) then
    return nil
  elseif exitCode == 0 then
    return true
  end

  return if contains(text, NO_UPDATE_MARK) then false else nil
end

-- The last error in the output of a command, or nil when it names none.
function M.failure(output: string): string?
  local found: string? = nil

  for line in string.gmatch(plain(output), "[^\r\n]+") do
    local message = string.match(line, `^%s*{ERROR_MARK}:?%s+(.+)$`)

    if message then
      found = message
    end
  end

  return found
end

-- How often VSO updates the system by itself, from its decoded config.json.
function M.schedule(config: any): string?
  local updates = if type(config) == "table" then config.updates else nil
  local schedule = if type(updates) == "table" then updates.schedule else nil

  return if type(schedule) == "string" then schedule else nil
end

return table.freeze(M)
