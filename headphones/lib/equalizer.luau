--!strict
-- The gains of the equalizer and how they are written.

local headset = require("./headset.luau")

local CUSTOM = "custom"
local THOUSAND = 1000
local STEPS = 24 -- of the line between two bands

local M = { CUSTOM = CUSTOM }

function M.flat(features: headset.Features): headset.Curve
  return { preset = CUSTOM, gains = table.create(#features.equalizer.frequencies, 0) }
end

-- The curve of the user, or a flat one: the headphones do not say the gains of a preset.
function M.own(curve: headset.Curve?, features: headset.Features): { number }
  return if curve and curve.gains then curve.gains else M.flat(features).gains :: { number }
end

-- The line through the gains, from 0 to 1 with a gain of 0 in the middle. `reach` is how much of the height the limits
-- take. It leaves each band flat, so that no point lies beyond the gains beside it.
function M.line(gains: { number }, limit: number, reach: number): { number }
  local points: { number } = {}

  local function add(gain: number)
    table.insert(points, 0.5 + gain / limit / 2 * reach)
  end

  for band = 1, #gains - 1 do
    for step = 0, STEPS - 1 do
      local passed = step / STEPS
      add(gains[band] + (gains[band + 1] - gains[band]) * passed * passed * (3 - 2 * passed))
    end
  end

  add(gains[#gains])

  return points
end

function M.withGain(gains: { number }, band: number, gain: number): headset.Curve
  local changed = table.clone(gains)
  changed[band] = gain

  return { preset = CUSTOM, gains = changed }
end

function M.frequency(hertz: number): string
  return if hertz >= THOUSAND then `{hertz // THOUSAND}k` else tostring(hertz)
end

function M.gain(decibels: number): string
  return if decibels > 0 then `+{decibels}` else tostring(decibels)
end

return table.freeze(M)
