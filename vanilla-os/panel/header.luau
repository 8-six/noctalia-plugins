--!strict
-- The name, the age of the last check, and the buttons for a new check and for the details.

local line = require("./line.luau")
local style = require("../ui/style.luau")

export type Button = { isEnabled: boolean, onClick: () -> () }

local SPACE, TYPE = style.SPACE, style.TYPE

local M = {}

local function iconButton(key: string, glyph: string, tooltip: string, button: Button): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    enabled = button.isEnabled,
    onClick = button.onClick,
  })
end

function M.draw(lastCheck: string, width: number, check: Button?, details: Button?): UiNode
  local buttons: { UiNode } = {}

  if check then
    table.insert(buttons, iconButton("check", "refresh", noctalia.tr("action.check"), check))
  end

  if details then
    table.insert(buttons, iconButton("details", "settings", noctalia.tr("details.title"), details))
  end

  local room = width - line.BADGE - #buttons * style.CONTROL.sm - 2 * SPACE.md

  return ui.row({ key = "header", gap = SPACE.md, align = "center" }, {
    line.glyph("versions", "primary/0.16", "primary"),
    ui.column({ key = "words", flexGrow = 1, align = "start" }, {
      ui.label({ text = noctalia.tr("title"), fontSize = TYPE.title, fontWeight = "bold", maxLines = 1 }),
      ui.label({
        key = "check",
        text = lastCheck,
        fontSize = TYPE.caption,
        color = "on_surface_variant",
        maxWidth = room,
        maxLines = 2,
        visible = lastCheck ~= "",
      }),
    }),
    ui.row({ key = "buttons", align = "center" }, buttons),
  })
end

return table.freeze(M)
