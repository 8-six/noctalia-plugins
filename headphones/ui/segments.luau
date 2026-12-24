--!strict
-- One of several, as equal parts of a block. `ui.segmented` makes each part as wide as its text, and has one row.

local style = require("./style.luau")

export type Option = { value: string, label: string, glyph: string? }

local SPACE, TYPE = style.SPACE, style.TYPE

local M = {}

local function part(option: Option, isPicked: boolean, width: number, onPick: (string) -> ()): UiNode
  local content = {
    ui.label({
      key = "label",
      text = option.label,
      fontSize = TYPE.mini,
      fontWeight = "medium",
      color = if isPicked then "on_surface" else "on_surface_variant",
      maxWidth = width,
      maxLines = 1,
    }),
  }

  if option.glyph then
    local color = if isPicked then "primary" else "on_surface_variant"
    table.insert(content, 1, ui.glyph({ key = "glyph", name = option.glyph, size = TYPE.title, color = color }))
  end

  return ui.column({
    key = option.value,
    width = width,
    gap = SPACE.xs,
    paddingV = SPACE.sm,
    radius = style.radius(style.RADIUS.lg),
    fill = if isPicked then "primary/0.18" else "surface_container_highest/0",
    align = "center",
    justify = "center",
    onClick = function()
      if not isPicked then
        onPick(option.value)
      end
    end,
  }, content)
end

function M.draw(
  key: string,
  options: { Option },
  picked: string?,
  columns: number,
  width: number,
  onPick: (string) -> ()
): UiNode
  local partWidth = (width - 2 * SPACE.xs) / columns
  local rows: { UiNode } = {}

  for first = 1, #options, columns do
    local parts: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #options) do
      table.insert(parts, part(options[i], options[i].value == picked, partWidth, onPick))
    end

    table.insert(rows, ui.row({ key = `row{first}` }, parts))
  end

  return ui.column({
    key = key,
    width = width,
    padding = SPACE.xs,
    radius = style.radius(style.RADIUS.xl),
    fill = "surface_container_highest/0.5",
  }, rows)
end

return table.freeze(M)
