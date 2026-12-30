--!strict
-- Grafana time expressions to epoch milliseconds: "now-6h", "now-1d/d", epoch, ISO 8601.
-- Rounding ("/d") uses the local offset, like Grafana in the browser: `from` rounds down, `to` up.

export type Span = { fromMs: number, toMs: number }

type Civil = { year: number, month: number, day: number }

local SECOND, MINUTE, HOUR, DAY = 1000, 60000, 3600000, 86400000
local EPOCH_SECONDS_DIGITS = 10
local LAST_COMMON_DAY = 28 -- every month has it

local UNIT_MS: { [string]: number? } = {
  ms = 1,
  s = SECOND,
  m = MINUTE,
  h = HOUR,
  d = DAY,
  w = 7 * DAY,
}

local M = {}

-- Days since 1970-01-01 for a civil date, and back (Howard Hinnant's algorithm).
local function daysFromCivil(year: number, month: number, day: number): number
  local y = if month <= 2 then year - 1 else year
  local era = y // 400
  local yearOfEra = y - era * 400
  local dayOfYear = (153 * ((month + 9) % 12) + 2) // 5 + day - 1

  return era * 146097 + yearOfEra * 365 + yearOfEra // 4 - yearOfEra // 100 + dayOfYear - 719468
end

-- "T17:14[:31[.313]][Z|-03:00]" in milliseconds after midnight UTC.
local function parseClock(text: string): number?
  local hours, minutes, rest = string.match(text, "^[T ](%d%d):(%d%d)(.*)$")

  if hours == nil or minutes == nil or rest == nil then
    return nil
  end

  local seconds, afterSeconds = string.match(rest, "^:(%d%d%.?%d*)(.*)$")
  local zone = afterSeconds or rest
  local ms = (tonumber(hours) :: number) * HOUR + (tonumber(minutes) :: number) * MINUTE
  ms += math.floor((tonumber(seconds) or 0) * SECOND + 0.5)

  if zone == "" or zone == "Z" then
    return ms
  end

  local sign, zoneHours, zoneMinutes = string.match(zone, "^([%+%-])(%d%d):?(%d%d)$")

  if sign == nil then
    return nil
  end

  local offset = (tonumber(zoneHours) :: number) * HOUR + (tonumber(zoneMinutes) :: number) * MINUTE

  return if sign == "+" then ms - offset else ms + offset
end

-- Without a zone the time is UTC: that is how Grafana writes it in links.
local function parseIso(text: string): number?
  local year, month, day, clock = string.match(text, "^(%d%d%d%d)%-(%d%d)%-(%d%d)(.*)$")

  if year == nil then
    return nil
  end

  local midnight = daysFromCivil(tonumber(year) :: number, tonumber(month) :: number, tonumber(day) :: number) * DAY

  if clock == "" then
    return midnight
  end

  local offset = parseClock(clock :: string)

  return if offset then midnight + offset else nil
end

local function civilFromDays(days: number): Civil
  local z = days + 719468
  local era = z // 146097
  local dayOfEra = z - era * 146097
  local yearOfEra = (dayOfEra - dayOfEra // 1460 + dayOfEra // 36524 - dayOfEra // 146096) // 365
  local dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra // 4 - yearOfEra // 100)
  local shifted = (5 * dayOfYear + 2) // 153
  local month = if shifted < 10 then shifted + 3 else shifted - 9

  return {
    year = yearOfEra + era * 400 + (if month <= 2 then 1 else 0),
    month = month,
    day = dayOfYear - (153 * shifted + 2) // 5 + 1,
  }
end

-- First day of the period that holds `day`, and of the next one.
local function periodDays(unit: string, day: number): (number, number)
  if unit == "d" then
    return day, day + 1
  end

  if unit == "w" then
    local monday = day - (day + 3) % 7 -- 1970-01-01 was a Thursday
    return monday, monday + 7
  end

  local date = civilFromDays(day)

  if unit == "y" then
    return daysFromCivil(date.year, 1, 1), daysFromCivil(date.year + 1, 1, 1)
  end

  local following = date.month + 1
  local nextMonth = if following > 12
    then daysFromCivil(date.year + 1, 1, 1)
    else daysFromCivil(date.year, following, 1)

  return daysFromCivil(date.year, date.month, 1), nextMonth
end

local function round(ms: number, unit: string, isEnd: boolean, offsetMs: number): number?
  local size = UNIT_MS[unit]

  if size and size < DAY then
    local start = ms // size * size
    return if isEnd then start + size - 1 else start
  end

  if size == nil and unit ~= "M" and unit ~= "y" then
    return nil
  end

  local first, following = periodDays(unit, (ms + offsetMs) // DAY)

  return (if isEnd then following * DAY - 1 else first * DAY) - offsetMs
end

-- `n` units before `ms`. Months and years follow the calendar.
local function shiftBack(ms: number, unit: string, n: number, offsetMs: number): number?
  local size = UNIT_MS[unit]

  if size then
    return ms - n * size
  end

  local months = if unit == "M" then n elseif unit == "y" then 12 * n else nil

  if months == nil then
    return nil
  end

  local today = (ms + offsetMs) // DAY
  local date = civilFromDays(today)
  local total = date.year * 12 + date.month - 1 - months
  local target = daysFromCivil(total // 12, total % 12 + 1, math.min(date.day, LAST_COMMON_DAY))

  return ms - (today - target) * DAY
end

local function parseRelative(text: string, isEnd: boolean, nowMs: number, offsetMs: number): number?
  local ms: number? = nowMs
  local rest = text

  while rest ~= "" and ms ~= nil do
    local sign, amount, unit, tail = string.match(rest, "^([%+%-])(%d*)(%a+)(.*)$")

    if sign then
      local n = tonumber(amount) or 1
      ms = shiftBack(ms, unit :: string, if sign == "-" then n else -n, offsetMs)
    else
      unit, tail = string.match(rest, "^/(%a+)(.*)$")
      ms = if unit then round(ms, unit, isEnd, offsetMs) else nil
    end

    rest = tail or ""
  end

  return ms
end

-- How far the clock of this place is from UTC, from one moment read in both. Luau takes any table as UTC, so the
-- difference is all in the fields.
function M.offsetBetween(here: any, utc: any): number
  return (os.time(here) - os.time(utc)) * SECOND
end

-- The clock and the local offset come from the caller, so results are reproducible.
function M.parse(expression: any, isEnd: boolean, nowMs: number, offsetMs: number?): number?
  if type(expression) == "number" then
    return expression
  end

  if type(expression) ~= "string" then
    return nil
  end

  local text = string.gsub(expression, "%s", "")

  if string.match(text, "^%d+$") then
    local n = tonumber(text) :: number
    return if #text <= EPOCH_SECONDS_DIGITS then n * SECOND else n
  end

  if string.sub(text, 1, 3) == "now" then
    return parseRelative(string.sub(text, 4), isEnd, nowMs, offsetMs or 0)
  end

  return parseIso(expression)
end

-- Both ends of a range, or nil when one is unreadable or they are not in order.
function M.resolve(from: any, to: any, nowMs: number, offsetMs: number?): Span?
  local fromMs = M.parse(from or "now-6h", false, nowMs, offsetMs)
  local toMs = M.parse(to or "now", true, nowMs, offsetMs)

  if fromMs == nil or toMs == nil or fromMs >= toMs then
    return nil
  end

  return { fromMs = fromMs, toMs = toMs }
end

-- Fixed ranges never need a refresh.
function M.isRelative(from: any, to: any): boolean
  local function mentionsNow(value: any): boolean
    return type(value) == "string" and string.find(value, "now", 1, true) ~= nil
  end

  return mentionsNow(from) or mentionsNow(to)
end

-- "6h" for now-6h..now, or "" when there is no short form.
function M.shortLabel(from: any, to: any): string
  if type(from) ~= "string" or (to ~= nil and to ~= "now") then
    return ""
  end

  return string.match(from, "^now%-(%d+%a+)$") or ""
end

return table.freeze(M)
