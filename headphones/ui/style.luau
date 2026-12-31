--!strict
-- The choices of the settings about looks, over what the shell scales. Call `follow` before drawing and when the
-- configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

-- The colors of a block that is on.
export type Block = { fill: string, border: string?, ink: string, mark: string }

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

local isQuiet = false

function M.follow()
  shell.follow()
  isQuiet = noctalia.getConfig("main_block") == "quiet"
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
