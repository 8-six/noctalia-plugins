--!strict
-- What the shell scales for its own controls and leaves to a plugin: corners, see-through cards and room for text. Every
-- surface has its own script, so the answers are kept here. Call `follow` before drawing and when the settings change.

local lit = require("./lit.luau")
local tokens = require("./tokens.luau")

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2

local M = { TRACK = "outline_variant/0.55" }

local cornerScale, textScale, uiScale, motionSpeed = 1, 1, 1, 1
local hasCardBorders = true
local cardFill = "surface_container"
local cardLit: lit.Look = {}

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

-- `ownTextScale` is a text size of the plugin's own settings.
function M.follow(ownTextScale: number?)
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  textScale = (ownTextScale or 1) * numberSetting("accessibility.font_scale", 0.5, 2.5)
  uiScale = numberSetting("accessibility.ui_scale", 0.25, 4)
  local hasMotion = noctalia.getSetting("shell.animation.enabled") ~= false
  motionSpeed = if hasMotion then numberSetting("shell.animation.speed", 0.1, 10) else 0
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  local opacity = opacities[tostring(noctalia.getSetting("shell.panel.transparency_mode"))] or 1
  cardFill = `surface_container/{opacity}`
  cardLit = { fill = `surface_container_high/{opacity}`, border = if hasCardBorders then "primary/0.6" else nil }
end

-- What a kept drawing depends on.
function M.stamp(): string
  return `{cornerScale}:{textScale}:{cardFill}:{hasCardBorders}`
end

-- A corner under the shell's corner scale. The host applies it only to its own controls, to progress
-- bars without a radius and to drop zones: those take the plain token.
function M.radius(token: number): number
  return math.floor(token * cornerScale + 0.5)
end

-- The corner of a mark that is too small for a token. It gets square together with everything else.
function M.softened(radius: number): number
  return radius * math.min(1, cornerScale)
end

-- A circle or a pill of this height.
function M.round(height: number): number
  return M.softened(height / 2)
end

-- Never under 1: a layout with smaller text keeps its room.
function M.textScale(): number
  return math.max(1, textScale)
end

-- Room for text of this size. The shell's font scale makes text larger without telling the plugin's layout.
function M.text(size: number): number
  return math.ceil(size * M.textScale())
end

-- What stands side by side has no room then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

function M.uiScale(): number
  return uiScale
end

-- 0 when the user turned the shell's animations off.
function M.motionSpeed(): number
  return motionSpeed
end

function M.hasCardBorders(): boolean
  return hasCardBorders
end

-- The background of the shell's cards, as see-through as theirs.
function M.cardFill(): string
  return cardFill
end

-- A card under the pointer that opens with a click.
function M.cardLit(): lit.Look
  return cardLit
end

return table.freeze(M)
