--!strict
-- One of a few, as equal parts of a bar. `ui.segmented` makes each part as wide as its text.

local chips = require("./chips.luau")
local style = require("./style.luau")

export type Option = chips.Option

local SPACE, TYPE = style.SPACE, style.TYPE

local M = {}

function M.draw(key: string, options: { Option }, picked: string?, width: number, onPick: (string) -> ()): UiNode
  local part = (width - 2 * SPACE.xs) / #options
  local children: { UiNode } = {}

  for i, option in options do
    local isPicked = option.value == picked
    local color = if isPicked then "primary" else "on_surface_variant"
    local content = {
      ui.label({
        key = "label",
        text = option.label,
        fontSize = TYPE.mini,
        fontWeight = "medium",
        color = color,
        maxWidth = part,
        maxLines = 1,
      }),
    }

    if option.glyph then
      table.insert(content, 1, ui.glyph({ key = "glyph", name = option.glyph, size = TYPE.title, color = color }))
    end

    children[i] = ui.column({
      key = option.value,
      width = part,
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

  return ui.row({
    key = key,
    width = width,
    padding = SPACE.xs,
    radius = style.radius(style.RADIUS.xl),
    fill = "surface_container_highest/0.5",
  }, children)
end

return table.freeze(M)
