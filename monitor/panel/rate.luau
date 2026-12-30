--!strict
-- A speed with its direction, in the color it has in the graph.

local format = require("../lib/format.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local ARROW = 13

local M = {}

function M.draw(role: "received" | "sent", bytes: number): UiNode
  return ui.row({ key = role, gap = style.SPACE.xs, align = "center" }, {
    ui.glyph({
      name = if role == "received" then "arrow-down" else "arrow-up",
      size = ARROW,
      color = style.color(role),
    }),
    label.value(format.rate(bytes)),
  })
end

return table.freeze(M)
