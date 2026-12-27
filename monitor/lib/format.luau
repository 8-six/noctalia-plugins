--!strict
-- Numbers as text, with the decimal separator of the user's language.

local UNITS = { "B", "kB", "MB", "GB", "TB" }
local STEP = 1024
local LARGEST = 1000 -- a value changes to the next unit before it takes four digits
local UNKNOWN = "–"
local MINUTE, HOUR, DAY = 60, 3600, 86400

local M = { UNKNOWN = UNKNOWN }

function M.number(value: number, decimals: number): string
  local text = string.format(`%.{decimals}f`, value)

  return (string.gsub(text, "%.", noctalia.tr("decimal_separator")))
end

function M.bytes(value: number): string
  local unit = 1

  while value >= LARGEST and unit < #UNITS do
    value /= STEP
    unit += 1
  end

  return `{M.number(value, if unit > 2 and value < 100 then 1 else 0)} {UNITS[unit]}`
end

-- Less than a kilobyte is the noise of an idle network.
function M.rate(value: number): string
  return `{M.bytes(if value < STEP then 0 else value)}/s`
end

function M.percent(share: number, decimals: number?): string
  return `{M.number(share * 100, decimals or 0)}%`
end

function M.degrees(celsius: number?): string
  return if celsius then `{math.round(celsius)} °C` else UNKNOWN
end

function M.duration(seconds: number): string
  local days, hours, minutes = seconds // DAY, seconds % DAY // HOUR, seconds % HOUR // MINUTE

  if days > 0 then
    return `{days} d {hours} h`
  elseif hours > 0 then
    return if minutes > 0 then `{hours} h {minutes} min` else `{hours} h`
  end

  return `{minutes} min`
end

return table.freeze(M)
