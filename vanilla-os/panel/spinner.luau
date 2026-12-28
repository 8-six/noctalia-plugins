--!strict
-- Takes the place of a box while its work goes on.

local motion = require("./motion.luau")
local style = require("../ui/style.luau")

local GLYPH = 16
local DEGREES = 360

local M = {}

function M.draw(state: motion.Motion, size: number): UiNode
  return ui.column({ key = "spinner", width = size, height = size, align = "center", justify = "center" }, {
    ui.glyph({
      name = "loader-2",
      size = GLYPH,
      color = style.color("primary"),
      rotation = motion.sweep(state) * DEGREES,
    }),
  })
end

return table.freeze(M)
