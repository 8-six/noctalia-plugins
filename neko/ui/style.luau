--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  -- As in the other plugins here, which are denser than the shell's cards.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14 }),
  TRACK = shell.TRACK,
  ON = "tertiary", -- somebody who is connected, a check that passed

  follow = shell.follow,
  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  uiScale = shell.uiScale,
  motionSpeed = shell.motionSpeed,
  cardFill = shell.cardFill,
  hasCardBorders = shell.hasCardBorders,
  cardLit = shell.cardLit,
}

-- What a card of this width has for its content.
function M.inside(width: number): number
  return width - 2 * M.GAP.card
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return ui.column({
    key = key,
    gap = gap or M.GAP.block,
    padding = M.GAP.card,
    radius = shell.radius(tokens.RADIUS.xl),
    fill = shell.cardFill(),
    border = if shell.hasCardBorders() then "outline_variant" else nil,
    align = "stretch",
  }, children)
end

return table.freeze(M)
