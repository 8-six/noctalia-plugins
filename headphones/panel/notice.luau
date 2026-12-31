--!strict
-- A card that asks before the headphones restart, or tells that they did not take a setting.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

export type Button = { key: string, label: string, isMain: boolean, onClick: () -> () }
export type Notice = {
  key: string,
  glyph: string,
  isError: boolean?,
  title: string,
  detail: string,
  buttons: { Button }?,
}

local SPACE, GAP = style.SPACE, style.GAP
local GLYPH = 16
local MAX_LINES = 6

local M = {}

function M.buttons(buttons: { Button }): UiNode
  local isStacked = style.isTextLarge()
  local children: { UiNode } = {}

  for i, button in buttons do
    children[i] = ui.button({
      key = button.key,
      text = button.label,
      fontSize = style.TYPE.caption,
      variant = if button.isMain then "primary" else "outline",
      controlSize = "sm",
      contentAlign = "center",
      flexGrow = if isStacked then 0 else 1,
      onClick = button.onClick,
    })
  end

  if isStacked then
    return ui.column({ key = "stack", gap = SPACE.sm, align = "stretch" }, children)
  end

  return ui.row({ key = "buttons", gap = SPACE.sm }, children)
end

function M.draw(notice: Notice, width: number): UiNode
  local color = if notice.isError then "error" else "primary"
  local inside = style.inside(width)
  local children = {
    ui.row({ key = "head", gap = SPACE.sm, align = "center" }, {
      ui.glyph({ key = "glyph", name = notice.glyph, size = GLYPH, color = color }),
      label.value(notice.title, {
        key = "title",
        fontWeight = "semibold",
        maxWidth = inside - GLYPH - SPACE.sm,
        maxLines = 2,
      }),
    }),
    label.quiet(notice.detail, { key = "detail", maxWidth = inside, maxLines = MAX_LINES }),
  }

  if notice.buttons then
    table.insert(children, M.buttons(notice.buttons))
  end

  return style.card({ key = `notice:{notice.key}`, gap = GAP.block, accent = color }, children)
end

return table.freeze(M)
