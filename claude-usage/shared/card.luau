--!strict
-- The cards of a panel, and the gaps in and between them.

local shell = require("./shell.luau")
local tokens = require("./tokens.luau")

-- `accent` tints the border of a card that asks for attention.
export type Card = { key: string, gap: number?, accent: string? }

local ACCENT = 0.5 -- of the color, on a border

local M = {
  GAP = table.freeze({ mark = 2, icon = 6, block = tokens.CARD_GAP, card = tokens.CARD_PADDING }),
}

-- What a card of this width has for its content.
function M.inside(width: number): number
  return width - 2 * M.GAP.card
end

-- The border of the shell's cards, which the user can turn off.
function M.border(): string?
  return if shell.hasCardBorders() then "outline_variant" else nil
end

function M.draw(card: Card, children: { UiNode }): UiNode
  local border = M.border()

  return ui.column({
    key = card.key,
    gap = card.gap or M.GAP.block,
    padding = M.GAP.card,
    radius = shell.radius(tokens.RADIUS.xl),
    fill = shell.cardFill(),
    border = if border and card.accent then `{card.accent}/{ACCENT}` else border,
    align = "stretch",
  }, children)
end

return table.freeze(M)
