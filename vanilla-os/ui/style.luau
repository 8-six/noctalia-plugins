--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

export type Meter = "blocks" | "bars" | "ticks"
export type Colors = "states" | "single" | "neutral"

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

local meter: Meter = "blocks"
local colors: Colors = "states"

function M.follow()
  shell.follow()
  meter = noctalia.getConfig("meter") or "blocks"
  colors = noctalia.getConfig("colors") or "states"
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

return table.freeze(M)
