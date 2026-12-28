--!strict
-- Takes the place of a small button while its work goes on.

local motion = require("./motion.luau")
local style = require("../ui/style.luau")

local SIZE = style.CONTROL.sm
local GLYPH = 16
local DEGREES = 360

local M = {}

function M.draw(state: motion.Motion): UiNode
  return ui.column({ key = "spinner", width = SIZE, height = SIZE, align = "center", justify = "center" }, {
    ui.glyph({
      name = "loader-2",
      size = GLYPH,
      color = style.color("primary"),
      rotation = motion.turn(state) * DEGREES,
    }),
  })
end

return table.freeze(M)
