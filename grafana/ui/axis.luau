--!strict
-- Round tick values for the vertical and time axes.

local types = require("../lib/types.luau")

export type Scale = { low: number, high: number, ticks: { number } }

local TARGET_STEPS = 3
local ROUND_STEPS = table.freeze({ 1, 2, 2.5, 5, 10 })
local BINARY = 1024
local BINARY_UNITS: { [string]: boolean } = {
  bytes = true,
  kbytes = true,
  mbytes = true,
  gbytes = true,
  binBps = true,
}

local MINUTE, HOUR, DAY = 60000, 3600000, 86400000
local TIME_STEPS = table.freeze({
  MINUTE,
  2 * MINUTE,
  5 * MINUTE,
  10 * MINUTE,
  15 * MINUTE,
  30 * MINUTE,
  HOUR,
  2 * HOUR,
  3 * HOUR,
  6 * HOUR,
  12 * HOUR,
  DAY,
  2 * DAY,
  7 * DAY,
  14 * DAY,
  30 * DAY,
  90 * DAY,
  365 * DAY,
})

local M = {}

local function roundStep(raw: number, unit: string?): number
  local base = 1

  if BINARY_UNITS[unit or ""] and raw >= 1 then
    base = BINARY ^ math.floor(math.log(raw, BINARY))
  end

  local scaled = raw / base
  local magnitude = 10 ^ math.floor(math.log10(scaled))

  for _, step in ROUND_STEPS do
    if step * magnitude >= scaled then
      return step * magnitude * base
    end
  end

  return 10 * magnitude * base
end

-- Limits the panel fixes stay; the others open up to the next round value.
function M.scale(model: types.Model): Scale
  local low, high = model.yMin or 0, model.yMax or 1

  if high - low < 1e-12 then
    local room = math.max(math.abs(high) * 0.1, 1e-3)
    low, high = low - room, high + room
  end

  local step = roundStep((high - low) / TARGET_STEPS, model.unit)

  if not model.yFixedMin then
    low = math.floor(low / step + 1e-9) * step
  end

  if not model.yFixedMax then
    high = math.ceil(high / step - 1e-9) * step
  end

  local ticks: { number } = {}

  for i = math.ceil(low / step - 1e-9), math.floor(high / step + 1e-9) do
    table.insert(ticks, i * step)
  end

  return { low = low, high = high, ticks = ticks }
end

-- Moments on round local times, at most `limit` of them.
function M.times(fromMs: number, toMs: number, limit: number): { number }
  local step = TIME_STEPS[#TIME_STEPS]

  for _, candidate in TIME_STEPS do
    if (toMs - fromMs) / candidate <= limit then
      step = candidate
      break
    end
  end

  local sign, hours, minutes = string.match(noctalia.formatTime("%z", fromMs // 1000), "([%+%-])(%d%d)(%d%d)")
  local offset = (tonumber(hours) or 0) * HOUR + (tonumber(minutes) or 0) * MINUTE

  if sign == "-" then
    offset = -offset
  end

  local times: { number } = {}
  local first = math.ceil((fromMs + offset) / step) * step - offset

  for time = first, toMs, step do
    table.insert(times, time)
  end

  return times
end

return table.freeze(M)
