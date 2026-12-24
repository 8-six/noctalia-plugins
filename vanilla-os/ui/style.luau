--!strict
-- What the shell scales for its own controls and leaves to a plugin: corners, see-through cards and
-- room for text. Call `follow` before drawing and when the configuration changes.

local tokens = require("../lib/tokens.luau")

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
}

local cornerScale, textScale, motionSpeed = 1, 1, 1
local hasCardBorders = true
local cardFill = "surface_container"

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

function M.follow()
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  textScale = numberSetting("accessibility.font_scale", 0.5, 2.5)
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  cardFill = `surface_container/{opacities[tostring(noctalia.getSetting("shell.panel.transparency_mode"))] or 1}`
  local hasMotion = noctalia.getSetting("shell.animation.enabled") ~= false
  motionSpeed = if hasMotion then numberSetting("shell.animation.speed", 0.1, 10) else 0
end

function M.radius(token: number): number
  return math.floor(token * cornerScale + 0.5)
end

-- A circle or a pill of this height, which gets square together with everything else.
function M.round(height: number): number
  return height / 2 * math.min(1, cornerScale)
end

-- Room for text of this size under the shell's font scale.
function M.text(size: number): number
  return math.ceil(size * math.max(1, textScale))
end

-- Two buttons with words no longer fit side by side then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

-- 0 when the user turned the shell's animations off.
function M.motionSpeed(): number
  return motionSpeed
end

function M.card(key: string, children: { UiNode }): UiNode
  return ui.column({
    key = key,
    gap = tokens.SPACE.md,
    padding = tokens.SPACE.lg,
    radius = M.radius(tokens.RADIUS.xl),
    fill = cardFill,
    border = if hasCardBorders then "outline_variant" else nil,
    align = "stretch",
  }, children)
end

return table.freeze(M)
