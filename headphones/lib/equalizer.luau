--!strict
-- The gains of the equalizer and how they are written.

local headset = require("./headset.luau")

local CUSTOM = "custom"
local THOUSAND = 1000

local M = { CUSTOM = CUSTOM }

function M.flat(features: headset.Features): headset.Curve
  return { preset = CUSTOM, gains = table.create(#features.equalizer.frequencies, 0) }
end

-- The curve of the user, or a flat one: the headphones do not say the gains of a preset.
function M.own(curve: headset.Curve?, features: headset.Features): { number }
  return if curve and curve.gains then curve.gains else M.flat(features).gains :: { number }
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
