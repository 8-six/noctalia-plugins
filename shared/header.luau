--!strict
-- The top of a panel: a name with a detail beside it, or the name of a page, and the buttons at the end. The plugin
-- translates `back`.

local label = require("./label.luau")
local shell = require("./shell.luau")
local tokens = require("./tokens.luau")

local SPACE = tokens.SPACE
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
  return ui.row({ key = "header", minHeight = tokens.CONTROL.sm, align = "center" }, {
    left,
    ui.spacer({ key = "gap", flexGrow = 1 }),
    ui.row({ key = "buttons", align = "center" }, buttons),
  })
end

function M.home(name: string, detail: string, width: number, buttons: { UiNode }): UiNode
  local room = width - #buttons * tokens.CONTROL.sm - 2 * SPACE.xs
  local isStacked = shell.isTextLarge()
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

function M.page(title: string, onBack: () -> (), buttons: { UiNode }?): UiNode
  return header(
    ui.row({ key = "heading", gap = SPACE.sm, align = "center" }, {
      M.button("back", "arrow-left", noctalia.tr("back"), onBack),
      label.value(title, { key = "title", fontSize = tokens.TYPE.title, fontWeight = "bold" }),
    }),
    buttons or {}
  )
end

return table.freeze(M)
