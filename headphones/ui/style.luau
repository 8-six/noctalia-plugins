--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local card = require("../shared/card.luau")
local lit = require("../shared/lit.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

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

local LIT_ACTIVE_FILL = "primary/0.28"

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  TRACK = shell.TRACK,

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  textScale = shell.textScale,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  motionSpeed = shell.motionSpeed,
  inside = card.inside,
  card = card.draw,
}

local PALETTES: { [string]: Palette? } = {
  single = { main = "primary", left = "primary", right = "primary", case = "primary" },
  sides = { main = "primary", left = "primary", right = "tertiary", case = "secondary" },
  neutral = { main = "on_surface", left = "on_surface", right = "on_surface", case = "on_surface" },
}

local meter: Meter = "blocks"
local palette: Palette = PALETTES.single :: Palette

function M.follow()
  shell.follow()
  meter = noctalia.getConfig("meter") or "blocks"
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.single :: Palette
end

function M.meter(): Meter
  return meter
end

function M.color(side: string): string
  return palette[side]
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
    fill = tile.fill or shell.cardFill(),
    border = tile.border or card.border(),
    align = "center",
    tooltip = tile.tooltip,
    onClick = tile.onClick,
  }, children)

  local look = shell.cardLit()

  return lit.on(`tile:{tile.key}`, node, {
    fill = if tile.fill then LIT_ACTIVE_FILL else look.fill,
    border = if tile.border then "primary" else look.border,
  })
end

return table.freeze(M)
