--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

-- `accent` tints the border of a card that asks for attention.
export type Card = { key: string, gap: number?, accent: string? }

export type Meter = "blocks" | "bars" | "ticks"
export type Colors = "states" | "single" | "neutral"
export type Progress = "steps" | "console" | "gauges"

local ACCENT = 0.5 -- of the color, on a border

local M = {
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  RADIUS = tokens.RADIUS,
  CONTROL = tokens.CONTROL,
  -- As in the Monitor and Grafana plugins, which are denser than the shell's cards.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14 }),
  TRACK = shell.TRACK,

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  textScale = shell.textScale,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  motionSpeed = shell.motionSpeed,
}

local meter: Meter = "blocks"
local colors: Colors = "states"
local progress: Progress = "steps"

function M.follow()
  shell.follow()
  meter = noctalia.getConfig("meter") or "blocks"
  colors = noctalia.getConfig("colors") or "states"
  progress = noctalia.getConfig("progress") or "steps"
end

function M.progress(): Progress
  return progress
end

function M.meter(): Meter
  return meter
end

-- The color of a state under the setting. A failure stays red, and what is quiet stays quiet.
function M.color(color: string): string
  if color == "error" or color == "on_surface_variant" or colors == "states" then
    return color
  end

  return if colors == "single" then "primary" else "on_surface"
end

-- What can be read on a color that `color` gave.
function M.on(color: string): string
  return if color == "on_surface" then "surface" else `on_{color}`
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
    radius = shell.radius(tokens.RADIUS.xl),
    fill = shell.cardFill(),
    border = if shell.hasCardBorders() then border else nil,
    align = "stretch",
  }, children)
end

return table.freeze(M)
