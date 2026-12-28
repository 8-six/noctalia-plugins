--!strict
-- The lines of a card, with a rule between them.

local style = require("../ui/style.luau")

local M = {}

function M.list(lines: { UiNode }): UiNode
  local children: { UiNode } = {}

  for i, node in lines do
    if i > 1 then
      table.insert(children, ui.box({ key = `rule{i}`, height = 1, fill = style.TRACK }))
    end

    table.insert(children, node)
  end

  return ui.column({ key = "lines", gap = style.SPACE.sm, align = "stretch" }, children)
end

return table.freeze(M)
