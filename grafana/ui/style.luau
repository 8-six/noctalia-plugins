--!strict
-- What has no token in a prop: sizes worked out from the shell's own, under the corner scale, the text
-- size and the borders the user chose for the shell. See lib/tokens.luau for what to try first.

local lit = require("../shared/lit.luau")
local tokens = require("../lib/tokens.luau")

type Sizes = {
  header: number, -- one of several numbers
  title: number, -- of a screen
  body: number?, -- nil at the normal size, which leaves the prop out: the shell's own size applies
  caption: number,
  dense: number, -- what stands beside a value
  mini: number, -- axes, legends and hints
}

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2

local SPACE, TYPE = tokens.SPACE, tokens.TYPE

local SIZES: { [string]: number? } = {
  header = TYPE.header,
  title = TYPE.title,
  body = TYPE.body,
  caption = TYPE.caption,
  dense = TYPE.dense,
  mini = TYPE.mini,
}

local M = {
  SPACE = table.freeze({ xs = SPACE.xs, sm = SPACE.sm, md = SPACE.md, lg = SPACE.lg, xl = 2 * SPACE.md }),
  TYPE = (table.clone(SIZES) :: any) :: Sizes, -- under the text scale of the plugin's settings
  RADIUS = tokens.RADIUS,
  LINE = tokens.LINE,
  FOCUS_BORDER = tokens.FOCUS_BORDER,
  THICK_BORDER = tokens.THICK_BORDER,
  CONTROL = tokens.CONTROL,
  GLYPH = table.freeze({ xs = TYPE.mini, sm = TYPE.body, lg = TYPE.header, xl = 2 * TYPE.title }), -- md is the default
}

local cornerScale, textScale, uiScale = 1, 1, 1
local hasCardBorders, hasInputBorders = true, true
local cardFill = "surface_container"
local cardLit: lit.Look = {}

M.TYPE.body = nil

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
  hasInputBorders = noctalia.getSetting("shell.input_borders") ~= false
  local mode = tostring(noctalia.getSetting("shell.panel.transparency_mode"))
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  cardFill = `surface_container/{opacities[mode] or 1}`
  cardLit = {
    fill = `surface_container_high/{opacities[mode] or 1}`,
    border = if hasCardBorders then "primary/0.6" else nil,
  }
  local sizes: { [string]: number? } = M.TYPE :: any

  for name, size in SIZES do
    sizes[name] = math.floor(size * ownTextScale * 2 + 0.5) / 2
  end

  if ownTextScale == 1 then
    M.TYPE.body = nil
  end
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

-- What stands beside a title has no room then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

-- Room for text. The shell's font scale makes text larger without telling the plugin's layout.
function M.text(size: number): number
  return math.ceil(size * math.max(1, textScale))
end

function M.uiScale(): number
  return uiScale
end

function M.hasCardBorders(): boolean
  return hasCardBorders
end

function M.hasInputBorders(): boolean
  return hasInputBorders
end

-- The background of the shell's cards, as see-through as theirs.
-- A card under the pointer that opens with a click.
function M.cardLit(): lit.Look
  return cardLit
end

function M.cardFill(): string
  return cardFill
end

return table.freeze(M)
