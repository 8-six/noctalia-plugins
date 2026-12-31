--!strict
-- What a short text says once it is read: a time, an address, a schedule, a color, the parts of a link. Each reader
-- answers nil at a text of another kind.

local encoding = require("./encoding.luau")

-- `name` is a key of the translations, or with `isLiteral` a name from the text itself.
export type Fact = { name: string?, value: string, isLiteral: boolean? }

local MINUTE, HOUR, DAY = 60, 3600, 86400
local THOUSAND = 1000
local FIRST_YEAR, LAST_YEAR = 1990, 2100 -- a number outside of these is no time
local SHORTEST, FARTHEST = 9, 1e11 -- letters, and what a date can hold
local ISO = "!%Y-%m-%dT%H:%M:%SZ"
local LOCAL = "%Y-%m-%d %H:%M:%S"
local RUNS, DAYS = 5, 366 * 4 -- of a schedule: how many to show, and how far to look, as February 29 needs

local M = {}

-- Of a number that counts seconds, or a thousandth, a millionth or a billionth of one.
local function fromNumber(text: string): number?
  local number = tonumber(text) or 0

  for _, scale in { 1, THOUSAND, THOUSAND ^ 2, THOUSAND ^ 3 } do
    local seconds = number / scale
    local year = tonumber(os.date("!%Y", math.min(seconds, FARTHEST))) or 0

    if #text >= SHORTEST and year >= FIRST_YEAR and year <= LAST_YEAR then
      return seconds // 1
    end
  end

  return nil
end

-- What to add to the time of a day, from its hours and its zone. nil when it is not one.
local function fromClock(text: string): number?
  local hour, minute, second, zone = string.match(text, "^[T ](%d%d):(%d%d):?(%d*)%.?%d*(.*)$")

  if hour == nil or minute == nil then
    return if text == "" then 0 else nil
  end

  local sign, ahead, more = string.match(zone or "", "^([+-])(%d%d):?(%d%d)$")
  local offset = (tonumber(ahead) or 0) * HOUR + (tonumber(more) or 0) * MINUTE
  local seconds = (tonumber(hour) or 0) * HOUR + (tonumber(minute) or 0) * MINUTE + (tonumber(second) or 0)

  return if sign == "-" then seconds + offset else seconds - offset
end

-- Since 1970, from a number or from a date of ISO 8601.
local function secondsOf(text: string): number?
  if string.find(text, "^%d+$") then
    return fromNumber(text)
  end

  local year, month, day, rest = string.match(text, "^(%d%d%d%d)%-(%d%d)%-(%d%d)(.*)$")
  local clock = if rest then fromClock(rest) else nil

  if clock == nil then
    return nil
  end

  return clock
    + os.time({ year = tonumber(year) or 0, month = tonumber(month) or 0, day = tonumber(day) or 0, hour = 0 })
end

function M.time(text: string): { Fact }?
  local seconds = secondsOf(text)

  if seconds == nil then
    return nil
  end

  return {
    { name = "local", value = noctalia.formatTime(LOCAL, seconds) },
    { name = "utc", value = os.date(ISO, seconds) },
    { name = "unix", value = string.format("%d", seconds) },
    { name = "unix_ms", value = string.format("%d", seconds * THOUSAND) },
  }
end

local function octets(number: number): string
  return string.format(
    "%d.%d.%d.%d",
    bit32.extract(number, 24, 8),
    bit32.extract(number, 16, 8),
    bit32.extract(number, 8, 8),
    bit32.extract(number, 0, 8)
  )
end

local function numberOf(address: string): number?
  local number = 0

  for part in string.gmatch(address, "%d+") do
    local value = tonumber(part) or 256

    if value > 255 then
      return nil
    end

    number = number * 256 + value
  end

  return number
end

-- An address of IPv4, alone or with the size of its network.
function M.address(text: string): { Fact }?
  local address, size = string.match(text, "^(%d+%.%d+%.%d+%.%d+)/?(%d*)$")
  local number = if address then numberOf(address) else nil
  local bits = if size == "" then 32 else tonumber(size)

  if number == nil or bits == nil or bits > 32 or (size == "" and string.find(text, "/", 1, true)) then
    return nil
  elseif size == "" then
    return {
      { name = "address", value = octets(number) },
      { name = "number", value = tostring(number) },
      { name = "hex", value = string.format("0x%08x", number) },
    }
  end

  local count = 2 ^ (32 - bits)
  local first = number // count * count
  local last = first + count - 1
  -- A network of one or two has no address of its own to leave out.
  local margin = if count > 2 then 1 else 0

  return {
    { name = "network", value = `{octets(first)}/{bits}` },
    { name = "mask", value = octets(2 ^ 32 - count) },
    { name = "first", value = octets(first + margin) },
    { name = "last", value = octets(last - margin) },
    { name = "broadcast", value = octets(last) },
    { name = "hosts", value = string.format("%d", count - 2 * margin) },
  }
end

local MONTHS = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" }
local WEEKDAYS = { "sun", "mon", "tue", "wed", "thu", "fri", "sat" }
local ALIASES: { [string]: string? } = {
  ["@hourly"] = "0 * * * *",
  ["@daily"] = "0 0 * * *",
  ["@midnight"] = "0 0 * * *",
  ["@weekly"] = "0 0 * * 0",
  ["@monthly"] = "0 0 1 * *",
  ["@yearly"] = "0 0 1 1 *",
  ["@annually"] = "0 0 1 1 *",
}

type Field = { [number]: boolean? }

local function valueOf(word: string, names: { string }?, first: number): number?
  local place = if names then table.find(names, string.lower(word)) else nil

  return if place then place - 1 + first else tonumber(word)
end

type Range = { from: number, to: number, step: number }

-- One part of a field, such as `*/15`, `8-18` or `mon`.
local function rangeOf(part: string, first: number, last: number, names: { string }?): Range?
  local range, step = string.match(string.gsub(part, "^%*", `{first}-{last}`), "^([^/]+)/?(%d*)$")

  if range == nil or step == "0" then
    return nil
  end

  local low, high = string.match(range, "^(%w+)%-(%w+)$")
  local from = valueOf(low or range, names, first)
  local to = if high then valueOf(high, names, first) elseif step ~= "" then last else from
  local own = { from = from or first - 1, to = to or last + 1, step = tonumber(step) or 1 }

  return if own.from >= first and own.to <= last then own else nil
end

-- The values that one field of a schedule allows, or nil when it is not a field.
local function field(text: string, first: number, last: number, names: { string }?): Field?
  local allowed: Field = {}

  for part in string.gmatch(text, "[^,]+") do
    local range = rangeOf(part, first, last, names)

    if range == nil then
      return nil
    end

    for value = range.from, range.to, range.step do
      allowed[value] = true
    end
  end

  return if next(allowed) ~= nil then allowed else nil
end

type Schedule = { minutes: Field, hours: Field, isDay: (seconds: number) -> boolean }

local function scheduleOf(text: string): Schedule?
  local parts = string.split((string.gsub(ALIASES[text] or text, "%s+", " ")), " ")

  if #parts ~= 5 then
    return nil
  end

  local minutes, hours = field(parts[1], 0, 59), field(parts[2], 0, 23)
  local days, months = field(parts[3], 1, 31), field(parts[4], 1, 12, MONTHS)
  local weekdays = field(parts[5], 0, 7, WEEKDAYS)

  if not (minutes and hours and days and months and weekdays) then
    return nil
  end

  -- With both a day and a weekday, cron runs on either.
  local isEither = parts[3] ~= "*" and parts[5] ~= "*"

  return {
    minutes = minutes,
    hours = hours,
    isDay = function(seconds)
      local date = os.date("!*t", seconds)
      local isMonthday = days[date.day] == true
      local isWeekday = weekdays[date.wday - 1] == true or (date.wday == 1 and weekdays[7] == true)

      return months[date.month] == true and (if isEither then isMonthday or isWeekday else isMonthday and isWeekday)
    end,
  }
end

-- The next runs. It counts on the clock of the wall, so a change to summer time moves them by an hour.
function M.cron(text: string, now: number): { Fact }?
  local schedule = scheduleOf(text)

  if schedule == nil then
    return nil
  end

  local wall = secondsOf(noctalia.formatTime(LOCAL, now)) or now
  local today = wall // DAY * DAY
  local facts: { Fact } = {}

  for day = today, today + DAYS * DAY, DAY do
    for minute = 0, if schedule.isDay(day) then DAY // MINUTE - 1 else -1 do
      local at = day + minute * MINUTE

      if at > wall and schedule.hours[minute // 60] and schedule.minutes[minute % 60] then
        table.insert(facts, { value = noctalia.formatTime("%Y-%m-%d %H:%M %a", at, "UTC") })

        if #facts == RUNS then
          return facts
        end
      end
    end
  end

  return if #facts > 0 then facts else nil
end

local function rgbOf(text: string): (number?, number?, number?)
  local hex = string.match(text, "^#(%x+)$")

  if hex and #hex == 3 then
    hex = string.gsub(hex, "%x", "%0%0")
  end

  if hex and (#hex == 6 or #hex == 8) then
    local one, two, three = string.match(hex, "^(%x%x)(%x%x)(%x%x)")
    return tonumber(one, 16), tonumber(two, 16), tonumber(three, 16)
  end

  local one, two, three = string.match(text, "^rgba?%(%s*(%d+)[%s,]+(%d+)[%s,]+(%d+)")

  return tonumber(one), tonumber(two), tonumber(three)
end

function M.color(text: string): { Fact }?
  local red, green, blue = rgbOf(string.lower(text))

  if not (red and green and blue) or math.max(red, green, blue) > 255 then
    return nil
  end

  local most, least = math.max(red, green, blue) / 255, math.min(red, green, blue) / 255
  local light, spread = (most + least) / 2, most - least
  local hue = 0

  if spread > 0 then
    if most == red / 255 then
      hue = (green - blue) / 255 / spread % 6
    elseif most == green / 255 then
      hue = (blue - red) / 255 / spread + 2
    else
      hue = (red - green) / 255 / spread + 4
    end
  end

  local saturation = if spread == 0 then 0 else spread / (1 - math.abs(2 * light - 1))

  return {
    { name = "hex", value = string.format("#%02x%02x%02x", red, green, blue) },
    { name = "rgb", value = `rgb({red}, {green}, {blue})` },
    { name = "hsl", value = string.format("hsl(%.0f, %.0f%%, %.0f%%)", hue * 60, saturation * 100, light * 100) },
  }
end

-- A form writes a space as a plus.
local function plain(text: string): string
  return encoding.fromPercent(text) or (string.gsub(text, "+", " "))
end

-- The parts of a link, with each parameter readable.
function M.link(text: string): { Fact }?
  local scheme, place, rest = string.match(text, "^(%a[%w+.-]*)://([^/?#%s]+)(%S*)$")

  if scheme == nil or place == nil or rest == nil then
    return nil
  end

  local path, query = string.match(rest, "^([^?#]*)%??([^#]*)")
  local fragment = string.match(rest, "#(.*)$")
  local facts: { Fact } = {
    { name = "scheme", value = scheme },
    { name = "host", value = place },
    { name = "path", value = if path == "" or path == nil then "/" else encoding.fromPercent(path) or path },
  }

  for pair in string.gmatch(query or "", "[^&]+") do
    local name, value = string.match(pair, "^([^=]*)=?(.*)$")
    table.insert(facts, { name = plain(name or ""), value = plain(value or ""), isLiteral = true })
  end

  if fragment then
    table.insert(facts, { name = "fragment", value = fragment })
  end

  return facts
end

return table.freeze(M)
