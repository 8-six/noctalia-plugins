--!strict
-- The first line of a card: what it is about, and its numbers at the end.

local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local HEIGHT = 18

local M = {}

function M.height(): number
  return style.text(HEIGHT)
end

function M.draw(title: string, numbers: { UiNode }): UiNode
  local children = {
    text.value(title, { fontWeight = "semibold" }),
    ui.spacer({ flexGrow = 1 }),
  }
  table.move(numbers, 1, #numbers, #children + 1, children)

  return ui.row({ key = "title", gap = style.SPACE.md, align = "center", height = M.height() }, children)
end

return table.freeze(M)
