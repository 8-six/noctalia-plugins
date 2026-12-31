--!strict
-- An icon in a circle of its own color, faint.

local style = require("../ui/style.luau")

local FAINT = 0.14
local SHARE = 0.52 -- of the circle

local M = {}

function M.draw(glyph: string, color: string, size: number, turn: number?): UiNode
  return ui.row(
    {
      key = "mark",
      width = size,
      height = size,
      radius = style.round(size),
      fill = `{color}/{FAINT}`,
      align = "center",
      justify = "center",
    },
    { ui.glyph({ key = "glyph", name = glyph, size = math.round(size * SHARE), color = color, rotation = turn or 0 }) }
  )
end

return table.freeze(M)
