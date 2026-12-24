--!strict
-- One of several, as small buttons that go on to the next line. The host cannot wrap a row, nor say how wide a button
-- is, so the lines are broken by an estimate.

local style = require("./style.luau")

export type Option = { value: string, label: string, glyph: string? } -- it has no room for the icon

local SPACE = style.SPACE
local GAP = SPACE.sm
local LETTER = 0.56 -- of the font size, on average
local PADDING = 2 * SPACE.md -- inside the host's button

local M = {}

local function widthOf(label: string): number
  return (utf8.len(label) or #label) * LETTER * style.text(style.TYPE.caption) + PADDING
end

function M.draw(key: string, options: { Option }, picked: string?, width: number, onPick: (string) -> ()): UiNode
  local rows: { { UiNode } } = {}
  local row: { UiNode } = {}
  local used = 0

  for _, option in options do
    local own = widthOf(option.label)

    if #rows == 0 or used + own > width then
      row, used = {}, 0
      table.insert(rows, row)
    end

    used += own + GAP

    table.insert(
      row,
      ui.button({
        key = option.value,
        text = option.label,
        fontSize = style.TYPE.caption,
        controlSize = "sm",
        contentAlign = "center",
        variant = if option.value == picked then "primary" else "secondary",
        onClick = function()
          onPick(option.value)
        end,
      })
    )
  end

  local children: { UiNode } = {}

  for i, buttons in rows do
    children[i] = ui.row({ key = `row{i}`, gap = GAP }, buttons)
  end

  return ui.column({ key = key, gap = GAP, align = "start" }, children)
end

return table.freeze(M)
