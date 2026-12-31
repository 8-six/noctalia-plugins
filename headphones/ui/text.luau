--!strict
-- The words and the icons of what the headphones have.

local headset = require("../lib/headset.luau")

local MODE_GLYPHS: { [headset.Mode]: string } = { anc = "ear-off", transparency = "ear", off = "headphones" }
local MIDDLE = 50 -- of the balance
local LEVELS = { "low", "medium", "high" }

local M = {}

function M.modeGlyph(mode: headset.Mode): string
  return MODE_GLYPHS[mode]
end

function M.mode(mode: headset.Mode): string
  return noctalia.tr(`mode.{mode}`)
end

function M.level(level: number): string
  return noctalia.tr(`level.{LEVELS[level + 1]}`)
end

-- Earbuds have two sides.
function M.isEarbuds(current: headset.Headset): boolean
  return string.find(table.concat(current.features.keys, " "), "left_", 1, true) ~= nil
end

function M.glyph(current: headset.Headset): string
  return if M.isEarbuds(current) then "device-airpods" else "headphones"
end

function M.status(current: headset.Headset): string
  return noctalia.tr(`status.{current.status}`)
end

function M.preset(curve: headset.Curve): string
  return noctalia.tr(`preset.{if curve.preset == "" then "unknown" else curve.preset}`)
end

-- "Right +50%" for 75: how much louder a side is, from the middle to the end.
function M.balance(value: number): string
  if value == MIDDLE then
    return noctalia.tr("balance.middle")
  end

  local side = if value > MIDDLE then "right" else "left"

  return noctalia.tr(`balance.{side}`, { percent = math.round(math.abs(value - MIDDLE) / MIDDLE * 100) })
end

function M.percent(level: number): string
  return `{level}%`
end

return table.freeze(M)
