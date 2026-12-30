--!strict
-- The first line of a card: what it is about, and what goes with it at the end.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local HEIGHT = 18

local M = {}

function M.draw(title: string, ending: { UiNode }?): UiNode
  local children = {
    label.value(title, { key = "words", fontWeight = "semibold" }),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if ending then
    table.move(ending, 1, #ending, #children + 1, children)
  end

  return ui.row({ key = "title", gap = style.SPACE.md, align = "center", minHeight = style.text(HEIGHT) }, children)
end

return table.freeze(M)
