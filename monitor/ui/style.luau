--!strict
-- What the shell scales for its own controls and leaves to a plugin: corners, see-through cards and room for text. Call
-- `follow` before drawing and when the configuration changes.

local tokens = require("../lib/tokens.luau")

-- Without a size, it follows its content. `isFilling` takes the room that is left in a column.
export type Card = { key: string, width: number?, height: number?, gap: number?, isFilling: boolean? }

export type Meter = "blocks" | "bars" | "ticks"
export type Chart = "line" | "columns"
export type Role = "processor" | "memory" | "graphics" | "disks" | "received" | "sent"
type Palette = { [Role]: UiColor }

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
  -- A whole computer on one screen is denser than the shell's cards, so these stand between its sizes.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14, group = 24 }),
  DENSE = 12, -- text, between mini and caption
  TRACK = "outline_variant/0.55",
}

local PALETTES: { [string]: Palette? } = {
  resources = {
    processor = "primary",
    memory = "tertiary",
    graphics = "primary",
    disks = "secondary",
    received = "primary",
    sent = "tertiary",
  },
  single = {
    processor = "primary",
    memory = "primary",
    graphics = "primary",
    disks = "primary",
    received = "primary",
    sent = "primary/0.5",
  },
  neutral = {
    processor = "on_surface",
    memory = "on_surface",
    graphics = "on_surface",
    disks = "on_surface",
    received = "on_surface",
    sent = "on_surface/0.5",
  },
}

local palette: Palette = PALETTES.resources :: Palette
local meter: Meter = "blocks"
local chart: Chart = "line"
local cornerScale, textScale = 1, 1
local hasCardBorders = true
local cardFill = "surface_container"

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

function M.follow()
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.resources :: Palette
  meter = noctalia.getConfig("meter") or "blocks"
  chart = noctalia.getConfig("chart") or "line"
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  textScale = numberSetting("accessibility.font_scale", 0.5, 2.5)
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  cardFill = `surface_container/{opacities[tostring(noctalia.getSetting("shell.panel.transparency_mode"))] or 1}`
end

function M.color(role: Role): UiColor
  return palette[role]
end

function M.meter(): Meter
  return meter
end

function M.chart(): Chart
  return chart
end

function M.radius(token: number): number
  return token * cornerScale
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

-- The list has no room for all its columns then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

function M.card(card: Card, children: { UiNode }): UiNode
  return ui.column({
    key = card.key,
    width = card.width,
    height = card.height,
    flexGrow = if card.isFilling then 1 else 0,
    gap = card.gap or M.GAP.block,
    padding = M.GAP.card,
    radius = M.radius(tokens.RADIUS.xl),
    fill = cardFill,
    border = if hasCardBorders then "outline_variant" else nil,
  }, children)
end

return table.freeze(M)
