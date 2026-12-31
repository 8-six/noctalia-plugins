--!strict
-- A card that says what is going on and what to do about it: a question, a refused setting, or why there are no
-- settings.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

export type Button = { key: string, label: string, isMain: boolean, onClick: () -> () }
export type Notice = {
  key: string,
  glyph: string,
  turn: number?, -- in degrees, for one that spins
  isError: boolean?,
  title: string,
  detail: string,
  buttons: { Button }?,
}

local SPACE, GAP = style.SPACE, style.GAP
local GLYPH = 16
local MAX_LINES = 6

local M = {}

local function buttonRow(buttons: { Button }): UiNode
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
  local color = if notice.isError then "error" else style.color("main")
  local inside = style.inside(width)
  local room = inside - GLYPH - SPACE.sm
  local children = {
    ui.row({ key = "head", gap = SPACE.sm, align = "center" }, {
      ui.glyph({ key = "glyph", name = notice.glyph, size = GLYPH, color = color, rotation = notice.turn or 0 }),
      label.value(notice.title, { key = "title", fontWeight = "semibold", maxWidth = room, maxLines = 2 }),
    }),
    label.quiet(notice.detail, { key = "detail", maxWidth = inside, maxLines = MAX_LINES }),
  }

  if notice.buttons then
    table.insert(children, buttonRow(notice.buttons))
  end

  return style.card({ key = `notice:{notice.key}`, gap = GAP.block, accent = color }, children)
end

return table.freeze(M)
