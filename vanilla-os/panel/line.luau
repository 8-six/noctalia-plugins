--!strict
-- One line of a card: a badge, a title over a detail, and what can be done with it at the end.

local style = require("../ui/style.luau")

export type Line = {
  key: string,
  badge: UiNode,
  title: string,
  detail: string,
  isError: boolean?,
  trailing: UiNode?,
  trailingWidth: number?,
  onClick: (() -> ())?,
}

local SPACE, TYPE = style.SPACE, style.TYPE
local BADGE = 36

local M = { BADGE = BADGE }

function M.badge(fill: string, child: UiNode): UiNode
  return ui.column({
    key = "badge",
    width = BADGE,
    height = BADGE,
    radius = style.radius(style.RADIUS.xl),
    fill = fill,
    align = "center",
    justify = "center",
  }, { child })
end

function M.glyph(name: string, fill: string?, color: string?): UiNode
  return M.badge(
    fill or "surface_container_highest",
    ui.glyph({ name = name, size = TYPE.header, color = color or "on_surface_variant" })
  )
end

-- Nothing to do here, in the place of a small button.
function M.done(): UiNode
  local size = style.CONTROL.sm

  return ui.column({ key = "done", width = size, height = size, align = "center", justify = "center" }, {
    ui.glyph({ name = "check", size = TYPE.title, color = "on_surface_variant" }),
  })
end

function M.draw(line: Line, width: number): UiNode
  local taken = if line.trailing then (line.trailingWidth or style.CONTROL.sm) + SPACE.md else 0
  local room = width - BADGE - SPACE.md - taken
  local lines = if style.isTextLarge() then 2 else 1
  local children = {
    line.badge,
    ui.column({ key = "words", flexGrow = 1, align = "start" }, {
      ui.label({ key = "title", text = line.title, fontWeight = "medium", maxWidth = room, maxLines = lines }),
      ui.label({
        key = "detail",
        text = line.detail,
        fontSize = TYPE.mini,
        color = if line.isError then "error" else "on_surface_variant",
        maxWidth = room,
        maxLines = lines,
      }),
    }),
  }

  if line.trailing then
    table.insert(children, line.trailing)
  end

  return ui.row({
    key = line.key,
    minHeight = BADGE,
    gap = SPACE.md,
    align = "center",
    onClick = line.onClick,
  }, children)
end

return table.freeze(M)
