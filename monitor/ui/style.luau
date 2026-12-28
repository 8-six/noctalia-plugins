--!strict
-- What the shell scales for its own controls and leaves to a plugin: corners, see-through cards and room for text. Call
-- `follow` before drawing and when the configuration changes.

local lit = require("../shared/lit.luau")
local tokens = require("../lib/tokens.luau")

-- Without a size, it follows its content. `isFilling` takes the room that is left in a column.
export type Card = { key: string, width: number?, height: number?, gap: number?, isFilling: boolean? }

export type List = "heat" | "plain" | "tree"
export type Meter = "blocks" | "bars" | "ticks"
export type Chart = "line" | "columns"
export type DiskCard = "graph" | "summary" | "volumes" | "space" | "speed"
-- What one card has of its own instead of the settings.
export type Look = { list: string?, meter: string?, chart: string?, color: string?, disk_card: string? }
export type Role = "processor" | "memory" | "graphics" | "disks" | "received" | "sent"
type Palette = { [Role]: UiColor }

local MAX_CORNER_SCALE = 2
local LARGE_TEXT = 1.2
local SECOND_PART = 0.5 -- of a color, for the second of two directions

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
local list: List = "heat"
local meter: Meter = "blocks"
local chart: Chart = "line"
local diskCard: DiskCard = "graph"
local own: Look = {}
local cornerScale, textScale, uiScale = 1, 1, 1
local hasCardBorders = true
local cardFill = "surface_container"
local cardLit: lit.Look = {}

local function numberSetting(path: string, low: number, high: number): number
  return math.clamp(tonumber(noctalia.getSetting(path)) or 1, low, high)
end

function M.follow()
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.resources :: Palette
  list = noctalia.getConfig("list") or "heat"
  meter = noctalia.getConfig("meter") or "blocks"
  chart = noctalia.getConfig("chart") or "line"
  diskCard = noctalia.getConfig("disk_card") or "graph"
  cornerScale = numberSetting("shell.corner_radius_scale", 0, MAX_CORNER_SCALE)
  textScale = numberSetting("accessibility.font_scale", 0.5, 2.5)
  uiScale = numberSetting("accessibility.ui_scale", 0.25, 4)
  hasCardBorders = noctalia.getSetting("shell.card_borders") ~= false
  local opacities: { [string]: number? } = tokens.CARD_OPACITY :: any
  local opacity = opacities[tostring(noctalia.getSetting("shell.panel.transparency_mode"))] or 1
  cardFill = `surface_container/{opacity}`
  cardLit = { fill = `surface_container_high/{opacity}`, border = if hasCardBorders then "primary/0.6" else nil }
end

-- Draws with the choices of one card.
function M.using(look: Look, draw: () -> UiNode): UiNode
  own = look
  local node = draw()
  own = {}

  return node
end

function M.color(role: Role): UiColor
  local color = own.color

  if color then
    return if role == "sent" then `{color}/{SECOND_PART}` else color
  end

  return palette[role]
end

function M.list(): List
  return own.list :: List? or list
end

function M.meter(): Meter
  return own.meter :: Meter? or meter
end

function M.chart(): Chart
  return own.chart :: Chart? or chart
end

function M.diskCard(): DiskCard
  return own.disk_card :: DiskCard? or diskCard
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

function M.uiScale(): number
  return uiScale
end

-- Room for text of this size under the shell's font scale.
function M.text(size: number): number
  return math.ceil(size * math.max(1, textScale))
end

-- The list has no room for all its columns then.
function M.isTextLarge(): boolean
  return textScale > LARGE_TEXT
end

-- A card under the pointer that opens with a click.
function M.cardLit(): lit.Look
  return cardLit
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
