--!strict
-- A label in a box of fixed width. A row measures a label by its text and ignores its width, so
-- columns only line up through a box like this one.

local M = {}

function M.new(key: string, width: number, align: "start" | "center" | "end", label: UiLabelProps): UiNode
  label.maxWidth = width
  label.maxLines = 1

  return ui.row({ key = key, width = width, justify = align, align = "center" }, { ui.label(label) })
end

return table.freeze(M)
