--!strict
-- A block that says what is going on and what to do about it: a question, a refused setting, or why there are no
-- settings.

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

local SPACE, TYPE = style.SPACE, style.TYPE
local ICON = SPACE.lg + SPACE.sm
local MAX_LINES = 6

local M = {}

local function buttonRow(buttons: { Button }): UiNode
  local isStacked = style.isTextLarge()
  local children: { UiNode } = {}

  for i, button in buttons do
    children[i] = ui.button({
      key = button.key,
      text = button.label,
      variant = if button.isMain then "primary" else "secondary",
      controlSize = "md",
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
  local room = width - 2 * SPACE.lg - ICON - SPACE.md
  local children = {
    ui.row({ key = "head", gap = SPACE.md, align = "center" }, {
      ui.glyph({ key = "glyph", name = notice.glyph, size = ICON, color = color, rotation = notice.turn or 0 }),
      ui.column({ key = "words", width = room, gap = SPACE.xs, align = "start" }, {
        ui.label({
          key = "title",
          text = notice.title,
          fontSize = TYPE.title,
          fontWeight = "semibold",
          maxWidth = room,
          maxLines = 2,
        }),
        ui.label({
          key = "detail",
          text = notice.detail,
          fontSize = TYPE.caption,
          color = "on_surface_variant",
          maxWidth = room,
          maxLines = MAX_LINES,
        }),
      }),
    }),
  }

  if notice.buttons then
    table.insert(children, buttonRow(notice.buttons))
  end

  return ui.column({
    key = `notice:{notice.key}`,
    gap = SPACE.md,
    padding = SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = `{color}/0.14`,
    align = "stretch",
  }, children)
end

return table.freeze(M)
