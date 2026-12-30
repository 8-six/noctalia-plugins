--!strict
-- The sizes of the panel's columns, whose cards end on the same line.

local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")

local WIDTH = 1268 - 2 * tokens.PANEL_PADDING -- of the manifest
local GAP = style.GAP.block
local SIDE = 430
local BODY = 520

local M = { HEADER = style.CONTROL.sm, WIDTH = WIDTH, GAP = GAP, SIDE = SIDE, MAIN = WIDTH - SIDE - GAP }

-- Of what is under the processor.
function M.bodyHeight(): number
  return style.text(BODY)
end

-- What a card of this width has for its content.
function M.inside(width: number): number
  return width - 2 * style.GAP.card
end

return table.freeze(M)
