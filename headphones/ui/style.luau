--!strict
-- What the shell scales for its own controls and leaves to a plugin: corners, see-through cards and
-- room for text. Call `follow` before drawing and when the configuration changes.

local lit = require("../shared/lit.luau")
local tokens = require("../lib/tokens.luau")

-- `accent` tints the border of a card that asks for attention.
export type Card = { key: string, gap: number?, accent: string? }

-- `fill` and `border` take the place of a card's own.
export type Tile = {
  key: string,
  width: number,
  height: number,
  fill: string?,
  border: string?,
  tooltip: string?,
  onClick: () -> (),
}

export type Meter = "blocks" | "bars" | "ticks"
type Palette = { [string]: string } -- by side, with `main` for the whole

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2
local LIT_ACTIVE_FILL = "primary/0.28"
local LIT_FILL, LIT_BORDER = "surface_container_high", "primary/0.6" -- of a tile under the pointer
local ACCENT = 0.5 -- of the color, on a border

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
  -- As in the Monitor and Grafana plugins, which are denser than the shell's cards.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14 }),
  DENSE = 12, -- text, between mini and caption
  TRACK = "outline_variant/0.55",
}

local PALETTES: { [string]: Palette? } = {
  single = { main = "primary", left = "primary", right = "primary", case = "primary" },
  sides = { main = "primary", left = "primary", right = "tertiary", case = "secondary" },
  neutral = { main = "on_surface", left = "on_surface", right = "on_surface", case = "on_surface" },
}

local cornerScale, textScale, motionSpeed, uiScale = 1, 1, 1, 1
local hasCardBorders = true
local cardFill = "surface_container"
local meter: Meter = "blocks"
local palette: Palette = PALETTES.single :: Palette

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

function M.follow()
  meter = noctalia.getConfig("meter") or "blocks"
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.single :: Palette
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  textScale = numberSetting("accessibility.font_scale", 0.5, 2.5)
  uiScale = numberSetting("accessibility.ui_scale", 0.25, 4)
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  cardFill = `surface_container/{opacities[tostring(noctalia.getSetting("shell.panel.transparency_mode"))] or 1}`
  local hasMotion = noctalia.getSetting("shell.animation.enabled") ~= false
  motionSpeed = if hasMotion then numberSetting("shell.animation.speed", 0.1, 10) else 0
end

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

-- Room for text of this size under the shell's font scale.
function M.text(size: number): number
  return math.ceil(size * math.max(1, textScale))
end

function M.textScale(): number
  return math.max(1, textScale)
end

-- Of the screen in use, in the units the panel is drawn in.
function M.screenHeight(): number
  local outputs = noctalia.outputs()
  local height = if outputs[1] then outputs[1].height else math.huge

  for _, output in outputs do
    if output.focused then
      height = output.height
    end
  end

  return height / uiScale
end

-- Two buttons with words no longer fit side by side then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

-- 0 when the user turned the shell's animations off.
function M.motionSpeed(): number
  return motionSpeed
end

function M.meter(): Meter
  return meter
end

function M.color(side: string): string
  return palette[side]
end

-- What a card of this width has for its content.
function M.inside(width: number): number
  return width - 2 * M.GAP.card
end

function M.card(card: Card, children: { UiNode }): UiNode
  local border = if card.accent then `{card.accent}/{ACCENT}` else "outline_variant"

  return ui.column({
    key = card.key,
    gap = card.gap or M.GAP.block,
    padding = M.GAP.card,
    radius = M.radius(tokens.RADIUS.xl),
    fill = cardFill,
    border = if hasCardBorders then border else nil,
    align = "stretch",
  }, children)
end

-- A small card that is a button as a whole.
function M.tile(tile: Tile, children: { UiNode }): UiNode
  local node = ui.row({
    key = tile.key,
    width = tile.width,
    height = tile.height,
    gap = M.GAP.block,
    paddingH = M.SPACE.md,
    radius = M.radius(tokens.RADIUS.xl),
    fill = tile.fill or cardFill,
    border = tile.border or if hasCardBorders then "outline_variant" else nil,
    align = "center",
    tooltip = tile.tooltip,
    onClick = tile.onClick,
  }, children)

  return lit.on(`tile:{tile.key}`, node, {
    fill = if tile.fill then LIT_ACTIVE_FILL else LIT_FILL,
    border = if tile.border then "primary" elseif hasCardBorders then LIT_BORDER else nil,
  })
end

return table.freeze(M)
