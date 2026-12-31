--!strict
-- One of several, as equal parts. `ui.segmented` makes each part as wide as its text, and has one row.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("./style.luau")

export type Option = { value: string, label: string, glyph: string? }

-- `isMain` is for the choice the card is about: its parts have a border, and the picked one the main color.
export type Choice = {
  key: string,
  options: { Option },
  picked: string?,
  columns: number,
  width: number,
  isMain: boolean?,
  onPick: (value: string) -> (),
}

local GAP = style.GAP
local HEIGHT, TALL = 28, 52 -- of a part with one line, and of one with its icon above the name
local GLYPH = 18

local M = {}

local function content(option: Option, color: string, isPicked: boolean, width: number): { UiNode }
  local nodes = {
    label.quiet(option.label, {
      key = "label",
      color = color,
      fontWeight = if isPicked then "medium" else "normal",
      maxWidth = width - GAP.mark,
    }),
  }

  if option.glyph then
    table.insert(nodes, 1, ui.glyph({ key = "glyph", name = option.glyph, size = GLYPH, color = color }))
  end

  return nodes
end

local function part(choice: Choice, option: Option, width: number): UiNode
  local isPicked = option.value == choice.picked
  local isMain = choice.isMain == true
  -- Alone in its row, it has room for the icon beside the name.
  local isWide = choice.columns == 1
  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isWide then ui.row else ui.column
  local color, fill = "on_surface_variant", "surface_container_highest/0"

  if isPicked then
    color = if isMain then "on_primary" else "on_surface"
    fill = if isMain then "primary" else "surface_container_highest"
  end

  local node = box({
    key = option.value,
    width = width,
    height = style.text(if option.glyph and not isWide then TALL else HEIGHT),
    gap = GAP.icon,
    radius = style.radius(style.RADIUS.md),
    fill = fill,
    border = if isMain and not isPicked then "outline_variant" else nil,
    align = "center",
    justify = "center",
    onClick = function()
      if not isPicked then
        choice.onPick(option.value)
      end
    end,
  }, content(option, color, isPicked, width))

  return if isPicked then node else lit.on(`{choice.key}:{option.value}`, node)
end

function M.draw(choice: Choice): UiNode
  local columns = choice.columns
  local width = (choice.width - (columns - 1) * GAP.icon) / columns
  local rows: { UiNode } = {}

  for first = 1, #choice.options, columns do
    local parts: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #choice.options) do
      table.insert(parts, part(choice, choice.options[i], width))
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = GAP.icon }, parts))
  end

  return ui.column({ key = choice.key, width = choice.width, gap = GAP.icon }, rows)
end

return table.freeze(M)
