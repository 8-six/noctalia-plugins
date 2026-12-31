--!strict
-- The gains of the equalizer and how they are written.

local headset = require("./headset.luau")

local CUSTOM = "custom"
local THOUSAND = 1000

local M = { CUSTOM = CUSTOM }

function M.flat(features: headset.Features): headset.Curve
  return { preset = CUSTOM, gains = table.create(#features.equalizer.frequencies, 0) }
end

-- nil for the preset of a model that does not say what is in it.
function M.gainsOf(curve: headset.Curve, features: headset.Features): { number }?
  local curves = features.equalizer.curves

  return curve.gains or (if curves then curves[curve.preset] else nil)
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
