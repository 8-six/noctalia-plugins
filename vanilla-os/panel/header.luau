--!strict
-- The top of the panel: a name with a detail beside it, or the name of a page, and the buttons at the end.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local SPACE = style.SPACE
local NAME = 100 -- what a name takes, on average

local M = {}

function M.button(key: string, glyph: string, tooltip: string, onClick: () -> (), isEnabled: boolean?): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    enabled = isEnabled ~= false,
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

function M.home(name: string, detail: string, width: number, buttons: { UiNode }): UiNode
  local room = width - #buttons * style.CONTROL.sm - 2 * SPACE.xs
  local isStacked = style.isTextLarge()
  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isStacked then ui.column else ui.row

  return header(
    box({ key = "brand", gap = if isStacked then 0 else SPACE.sm, paddingH = SPACE.xs }, {
      label.value(name, { key = "name", fontWeight = "semibold", maxWidth = room }),
      label.quiet(detail, {
        key = "detail",
        maxWidth = if isStacked then room else room - NAME - SPACE.sm,
        visible = detail ~= "",
      }),
    }),
    buttons
  )
end

function M.page(title: string, onBack: () -> (), buttons: { UiNode }): UiNode
  return header(
    ui.row({ key = "heading", gap = SPACE.sm, align = "center" }, {
      M.button("back", "arrow-left", noctalia.tr("details.back"), onBack),
      label.value(title, { key = "title", fontSize = style.TYPE.title, fontWeight = "bold" }),
    }),
    buttons
  )
end

return table.freeze(M)
