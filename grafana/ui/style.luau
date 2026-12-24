--!strict
-- The shell's tokens as a plugin can use them: under the corner scale, the text size and the borders
-- the user chose for the shell.

local tokens = require("../lib/tokens.luau")

local MAX_CORNER_SCALE = 2
local HERO_RATIO = 1.7 -- the number a card is about, beside a header

local SPACE, TYPE = tokens.SPACE, tokens.TYPE

local SIZES = table.freeze({
  hero = TYPE.header * HERO_RATIO,
  header = TYPE.header, -- one of several numbers
  title = TYPE.title, -- screen title
  body = TYPE.body,
  caption = TYPE.caption,
  mini = TYPE.mini, -- axes, legends and hints
})

local M = {
  SPACE = table.freeze({ xs = SPACE.xs, sm = SPACE.sm, md = SPACE.md, lg = SPACE.lg, xl = 2 * SPACE.md }),
  TYPE = table.clone(SIZES), -- under the text scale of the plugin's settings
  RADIUS = tokens.RADIUS,
  BORDER = tokens.BORDER,
  FOCUS_BORDER = tokens.FOCUS_BORDER,
  THICK_BORDER = tokens.THICK_BORDER,
  CONTROL = tokens.CONTROL,
  GLYPH = table.freeze({ xs = TYPE.mini, sm = TYPE.body, md = tokens.GLYPH, lg = TYPE.header, xl = 2 * tokens.GLYPH }),
}

local cornerScale, textScale, uiScale = 1, 1, 1
local hasCardBorders = true

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

-- Reads what the shell is set to. Every surface has its own script, so the answer is kept here instead
-- of being passed around. Call it before drawing and when the configuration changes.
function M.follow(ownTextScale: number)
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  uiScale = numberSetting("accessibility.ui_scale", 0.25, 4)
  textScale = ownTextScale * numberSetting("accessibility.font_scale", 0.5, 2.5)
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local sizes: { [string]: number } = M.TYPE :: any

  for name, size in SIZES :: any do
    sizes[name] = math.floor(size * ownTextScale * 2 + 0.5) / 2
  end
end

-- What a kept drawing depends on.
function M.stamp(): string
  return `{cornerScale}:{textScale}`
end

-- A corner under the shell's corner scale. The host applies it only to its own controls.
function M.radius(token: number): number
  return math.floor(token * cornerScale + 0.5)
end

-- A circle or a pill of this height, which gets square together with everything else.
function M.round(height: number): number
  return height / 2 * math.min(1, cornerScale)
end

-- Room for text. The shell's font scale makes text larger without telling the plugin's layout.
function M.text(size: number): number
  return math.ceil(size * math.max(1, textScale))
end

-- Pixels of the screen in the units a plugin draws in.
function M.fromScreen(pixels: number): number
  return pixels / uiScale
end

function M.hasCardBorders(): boolean
  return hasCardBorders
end

return table.freeze(M)
