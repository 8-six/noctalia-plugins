--!strict
-- The top of the panel: the name with a detail beside it, or the name of a page.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local SPACE = style.SPACE

local M = {}

function M.button(key: string, glyph: string, tooltip: string, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
  })
end

local function header(left: UiNode, buttons: { UiNode }): UiNode
  return ui.row({ key = "header", minHeight = style.CONTROL.sm, align = "center" }, {
    left,
    ui.spacer({ key = "gap", flexGrow = 1 }),
    ui.row({ key = "buttons", align = "center" }, buttons),
  })
end

function M.home(buttons: { UiNode }): UiNode
  return header(
    ui.row({ key = "brand", gap = SPACE.sm, paddingH = SPACE.xs, align = "center" }, {
      label.value("Neko", { key = "name", fontWeight = "semibold" }),
      label.quiet(noctalia.tr("subtitle"), { key = "detail" }),
    }),
    buttons
  )
end

function M.page(title: string, onBack: () -> ()): UiNode
  return header(
    ui.row({ key = "heading", gap = SPACE.sm, align = "center" }, {
      M.button("back", "arrow-left", noctalia.tr("back"), onBack),
      label.value(title, { key = "title", fontSize = style.TYPE.title, fontWeight = "bold" }),
    }),
    {}
  )
end

return table.freeze(M)
