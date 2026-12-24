--!strict
-- The words and the icons of what the headphones have.

local battery = require("../lib/battery.luau")
local headset = require("../lib/headset.luau")

local MODE_GLYPHS: { [headset.Mode]: string } = { anc = "ear-off", transparency = "ear", off = "headphones" }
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

function M.percent(level: number): string
  return `{level}%`
end

-- "Left 80%, right 75%", in the order of the panel.
function M.batteries(batteries: { [string]: headset.Battery? }): string
  local parts: { string } = {}

  for _, side in battery.SIDES do
    local current = batteries[side]

    if current then
      table.insert(parts, `{noctalia.tr(`battery.{side}`)} {M.percent(current.level)}`)
    end
  end

  return table.concat(parts, " · ")
end

return table.freeze(M)
