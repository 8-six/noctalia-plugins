--!strict
-- One line of a card: an icon, a title over a detail, and a control at the end.

local style = require("../ui/style.luau")

export type Line = {
  key: string,
  glyph: string?,
  title: string,
  detail: string?,
  isOn: boolean?,
  trailing: UiNode,
  trailingWidth: number,
  onClick: (() -> ())?,
}

local SPACE, TYPE = style.SPACE, style.TYPE
local BADGE = 36
local TOGGLE_WIDTH = 40
local CHEVRON = TYPE.title

local M = { BADGE = BADGE }

function M.badge(glyph: string, isOn: boolean): UiNode
  return ui.column({
    key = "badge",
    width = BADGE,
    height = BADGE,
    radius = style.radius(style.RADIUS.xl),
    fill = if isOn then "primary/0.18" else "surface_container_highest",
    align = "center",
    justify = "center",
  }, {
    ui.glyph({ name = glyph, size = TYPE.header, color = if isOn then "primary" else "on_surface_variant" }),
  })
end

function M.draw(line: Line, width: number): UiNode
  local badge = if line.glyph then BADGE + SPACE.md else 0
  local room = width - badge - line.trailingWidth - SPACE.md
  local lines = if style.isTextLarge() then 2 else 1

  local children = {
    ui.column({ key = "words", flexGrow = 1, align = "start" }, {
      ui.label({ key = "title", text = line.title, fontWeight = "medium", maxWidth = room, maxLines = lines }),
      ui.label({
        key = "detail",
        text = line.detail or "",
        fontSize = TYPE.mini,
        color = "on_surface_variant",
        maxWidth = room,
        maxLines = 2,
        visible = line.detail ~= nil,
      }),
    }),
    line.trailing,
  }

  if line.glyph then
    table.insert(children, 1, M.badge(line.glyph, line.isOn == true))
  end

  return ui.row({
    key = line.key,
    minHeight = BADGE,
    gap = SPACE.md,
    align = "center",
    onClick = line.onClick,
  }, children)
end

function M.toggle(
  key: string,
  glyph: string?,
  title: string,
  detail: string?,
  isOn: boolean,
  width: number,
  onChange: (boolean) -> ()
): UiNode
  return M.draw({
    key = key,
    glyph = glyph,
    title = title,
    detail = detail,
    isOn = isOn,
    trailing = ui.toggle({
      key = "toggle",
      checked = isOn,
      onChange = function(checked)
        onChange(checked == "true")
      end,
    }),
    trailingWidth = TOGGLE_WIDTH,
  }, width)
end

-- The whole line opens the page.
function M.link(key: string, glyph: string, title: string, detail: string?, width: number, onClick: () -> ()): UiNode
  return M.draw({
    key = key,
    glyph = glyph,
    title = title,
    detail = detail,
    trailing = ui.glyph({ key = "chevron", name = "chevron-right", size = CHEVRON, color = "on_surface_variant" }),
    trailingWidth = CHEVRON,
    onClick = onClick,
  }, width)
end

return table.freeze(M)
