--!strict
-- Sizes that have no token in a prop, over what the shell scales. Call `follow` before drawing and when the configuration
-- changes. See shared/tokens.luau for what to try first.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local SPACE, TYPE = tokens.SPACE, tokens.TYPE

local M = {
  SPACE = table.freeze({ xs = SPACE.xs, sm = SPACE.sm, md = SPACE.md, lg = SPACE.lg, xl = 2 * SPACE.md }),
  TYPE = table.freeze({
    header = TYPE.header, -- one of several numbers
    title = TYPE.title, -- of a screen
    body = nil :: number?, -- the shell's own size, which leaves the prop out
    caption = TYPE.caption,
    dense = TYPE.dense, -- what stands beside a value
    mini = TYPE.mini, -- axes, legends and hints
  }),
  RADIUS = tokens.RADIUS,
  CARD_GAP = tokens.CARD_GAP,
  CARD_PADDING = tokens.CARD_PADDING,
  TRACK = shell.TRACK,
  LINE = tokens.LINE,
  FOCUS_BORDER = tokens.FOCUS_BORDER,
  THICK_BORDER = tokens.THICK_BORDER,
  CONTROL = tokens.CONTROL,
  GLYPH = table.freeze({ xs = TYPE.mini, sm = TYPE.body, lg = TYPE.header, xl = 2 * TYPE.title }), -- md is the default

  stamp = shell.stamp,
  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  hasCardBorders = shell.hasCardBorders,
  cardFill = shell.cardFill,
  cardLit = shell.cardLit,
}

local hasInputBorders = true

function M.follow()
  shell.follow()
  hasInputBorders = noctalia.getSetting("shell.input_borders") ~= false
end

function M.hasInputBorders(): boolean
  return hasInputBorders
end

return table.freeze(M)
