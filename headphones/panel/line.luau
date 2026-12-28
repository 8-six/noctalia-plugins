--!strict
-- One line of a card: an icon, a title over a detail, and what can be done with it at the end.

local label = require("../ui/label.luau")
local style = require("../ui/style.luau")

export type Line = {
  key: string,
  glyph: string?,
  color: string?, -- of the icon
  title: string,
  detail: string?,
  trailing: UiNode?,
  trailingWidth: number?, -- a small button's, when it is missing
  onClick: (() -> ())?,
}

local SPACE, GAP = style.SPACE, style.GAP
local ICON, GLYPH = 20, 16
local TOGGLE_WIDTH = 40
local VALUE_WIDTH = 170 -- of what a line that opens a page says at its end

local M = {}

function M.draw(line: Line, width: number): UiNode
  local icon = if line.glyph then ICON + GAP.block else 0
  local taken = if line.trailing then (line.trailingWidth or style.CONTROL.sm) + SPACE.md else 0
  local room = width - icon - taken
  local lines = if style.isTextLarge() then 2 else 1
  local words = { label.value(line.title, { key = "title", maxWidth = room, maxLines = lines }) }
  local children: { UiNode } = {}

  if line.detail then
    table.insert(
      words,
      label.quiet(line.detail, {
        key = "detail",
        maxWidth = room,
        maxLines = lines,
      })
    )
  end

  if line.glyph then
    table.insert(
      children,
      ui.row({ key = "icon", width = ICON, justify = "center" }, {
        ui.glyph({ key = "glyph", name = line.glyph, size = GLYPH, color = line.color or "on_surface_variant" }),
      })
    )
  end

  table.insert(children, ui.column({ key = "words", flexGrow = 1, gap = GAP.mark, align = "start" }, words))

  if line.trailing then
    table.insert(children, line.trailing)
  end

  return ui.row({
    key = line.key,
    minHeight = style.CONTROL.sm,
    gap = GAP.block,
    align = "center",
    onClick = line.onClick,
  }, children)
end

-- The lines of a card, with a rule between them.
function M.list(lines: { UiNode }): UiNode
  local children: { UiNode } = {}

  for i, node in lines do
    if i > 1 then
      table.insert(children, ui.box({ key = `rule{i}`, height = 1, fill = style.TRACK }))
    end

    table.insert(children, node)
  end

  return ui.column({ key = "lines", gap = SPACE.sm, align = "stretch" }, children)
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
    color = if isOn then style.color("main") else nil,
    title = title,
    detail = detail,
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

-- The whole line opens the page, and says at its end what is set there.
function M.link(key: string, glyph: string, title: string, value: string, width: number, onClick: () -> ()): UiNode
  local isStacked = style.isTextLarge()
  local ending = { ui.glyph({ key = "chevron", name = "chevron-right", size = GLYPH, color = "on_surface_variant" }) }

  if not isStacked then
    table.insert(ending, 1, label.quiet(value, { key = "value", maxWidth = VALUE_WIDTH }))
  end

  return M.draw({
    key = key,
    glyph = glyph,
    title = title,
    detail = if isStacked then value else nil,
    trailing = ui.row({ key = "ending", gap = GAP.icon, align = "center" }, ending),
    trailingWidth = if isStacked then GLYPH else VALUE_WIDTH + GAP.icon + GLYPH,
    onClick = onClick,
  }, width)
end

return table.freeze(M)
