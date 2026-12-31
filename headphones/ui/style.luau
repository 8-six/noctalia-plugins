--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

-- The colors of a block that is on.
export type Block = { fill: string, border: string?, ink: string, mark: string }

export type Meter = "blocks" | "bars" | "ticks"
type Palette = { [string]: string } -- by side, with `main` for the whole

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
  border = card.border,
  cardFill = shell.cardFill,
  cardLit = shell.cardLit,
}

local PALETTES: { [string]: Palette? } = {
  single = { main = "primary", left = "primary", right = "primary", case = "primary" },
  sides = { main = "primary", left = "primary", right = "tertiary", case = "secondary" },
  neutral = { main = "on_surface", left = "on_surface", right = "on_surface", case = "on_surface" },
}

local meter: Meter = "blocks"
local isQuiet = false
local palette: Palette = PALETTES.single :: Palette

function M.follow()
  shell.follow()
  isQuiet = noctalia.getConfig("main_block") == "quiet"
  meter = noctalia.getConfig("meter") or "blocks"
  palette = PALETTES[tostring(noctalia.getConfig("colors"))] or PALETTES.single :: Palette
end

function M.meter(): Meter
  return meter
end

function M.color(side: string): string
  return palette[side]
end

-- Whether the user wants the block that is on with an outline only.
function M.isQuiet(): boolean
  return isQuiet
end

function M.block(color: string): Block
  if isQuiet then
    return { fill = `{color}/0.12`, border = color, ink = "on_surface", mark = color }
  end

  return { fill = color, border = nil, ink = `on_{color}`, mark = `on_{color}` }
end

return table.freeze(M)
