--!strict
-- The bar under a form. It stays in place while the form scrolls, and asks before losing changes.

local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

local LEAVING = "leave"

local M = {}

function M.draw(left: { UiNode }, right: { UiNode }): UiNode
  local children = table.clone(left)
  table.insert(children, ui.spacer({ key = "gap", flexGrow = 1 }))
  table.move(right, 1, #right, #children + 1, children)

  return ui.row({ key = "footer", height = style.CONTROL.lg, gap = style.SPACE.sm, align = "center" }, children)
end

-- Leaves at once when nothing changed; otherwise the footer turns into the question.
function M.leave(self: Panel, isDirty: boolean, view: string)
  if isDirty and self.isConfirming ~= LEAVING then
    self.isConfirming = LEAVING
    context.invalidate(self)
  else
    context.go(self, view)
  end
end

function M.question(self: Panel, view: string): UiNode?
  if self.isConfirming ~= LEAVING then
    return nil
  end

  return M.draw({
    ui.glyph({ name = "alert-triangle", size = style.GLYPH.md, color = "error" }),
    ui.label({ text = noctalia.tr("common.unsaved"), fontSize = style.TYPE.body, color = "on_surface" }),
  }, {
    kit.button("keep", noctalia.tr("common.keep_editing"), nil, "ghost", function()
      self.isConfirming = nil
      context.invalidate(self)
    end),
    kit.button("discard", noctalia.tr("common.discard"), "trash", "destructive", function()
      context.go(self, view)
    end),
  })
end

function M.deleteButton(self: Panel, run: () -> ()): UiNode
  local isArmed = self.isConfirming == "delete"

  return kit.button(
    "delete",
    noctalia.tr(if isArmed then "common.confirm_delete" else "common.delete"),
    "trash",
    if isArmed then "destructive" else "outline",
    function()
      context.confirm(self, "delete", run)
    end
  )
end

return table.freeze(M)
