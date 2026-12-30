--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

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

local SECOND_PART = 0.5 -- of a color, for the second of two directions

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
  -- A whole computer on one screen is denser than the shell's cards, so these stand between its sizes.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14, group = 24 }),
  TRACK = shell.TRACK,

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  cardLit = shell.cardLit,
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

function M.follow()
  shell.follow()
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.resources :: Palette
  list = noctalia.getConfig("list") or "heat"
  meter = noctalia.getConfig("meter") or "blocks"
  chart = noctalia.getConfig("chart") or "line"
  diskCard = noctalia.getConfig("disk_card") or "graph"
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

function M.card(card: Card, children: { UiNode }): UiNode
  return ui.column({
    key = card.key,
    width = card.width,
    height = card.height,
    flexGrow = if card.isFilling then 1 else 0,
    gap = card.gap or M.GAP.block,
    padding = M.GAP.card,
    radius = shell.radius(tokens.RADIUS.xl),
    fill = shell.cardFill(),
    border = if shell.hasCardBorders() then "outline_variant" else nil,
  }, children)
end

return table.freeze(M)
