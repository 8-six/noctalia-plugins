--!strict
-- The free cells behind the cards: a small cross at each corner and a thin line along each side, stronger near the
-- place of the held card.

local bento = require("./bento.luau")
local lattice = require("./lattice.luau")
local stack = require("./stack.luau")

export type Rect = { x: number, y: number, width: number, height: number }

type Props = {
  places: bento.Places,
  rows: number,
  unit: number, -- pixels of a column, with its gap
  row: number, -- pixels of a row, with its gap
  gap: number,
  width: number,
  height: number,
  target: Rect?, -- where the held card would go
}

local CROSS = 9
local CUT = 14 -- from a corner to where the line begins
local CROSS_OPACITY, CROSS_GAIN = 0.24, 0.35
local LINE_OPACITY, LINE_GAIN = 0.075, 0.12
local REACH = 230 -- pixels from the target to where nothing gets stronger

local M = {}

-- From 0, out of reach, to 1, at the target.
local function closeness(target: Rect?, x: number, y: number): number
  if target == nil then
    return 0
  end

  local across = math.max(target.x - x, 0, x - target.x - target.width)
  local down = math.max(target.y - y, 0, y - target.y - target.height)
  local near = math.max(1 - math.sqrt(across * across + down * down) / REACH, 0)

  return near * near
end

-- A bar around a point.
local function bar(key: string, x: number, y: number, width: number, height: number, opacity: number): UiNode
  local box = ui.box({ key = key, width = width, height = height, fill = "on_surface", opacity = opacity })

  return stack.at(x - width / 2, y - height / 2, box)
end

local function marks(props: Props, line: lattice.Line, y: number): { UiNode }
  local bars: { UiNode } = {}
  local top = y * props.row - props.gap / 2
  local middle = top + props.row / 2

  for _, x in line.across do
    local center = (x + 0.5) * props.unit - props.gap / 2
    local opacity = LINE_OPACITY + LINE_GAIN * closeness(props.target, center, top)
    table.insert(bars, bar(`across{x}`, center, top, props.unit - 2 * CUT, 1, opacity))
  end

  for _, x in line.down do
    local left = x * props.unit - props.gap / 2
    local opacity = LINE_OPACITY + LINE_GAIN * closeness(props.target, left, middle)
    table.insert(bars, bar(`down{x}`, left, middle, 1, props.row - 2 * CUT, opacity))
  end

  for _, x in line.crosses do
    local left = x * props.unit - props.gap / 2
    local opacity = CROSS_OPACITY + CROSS_GAIN * closeness(props.target, left, top)
    table.insert(bars, bar(`flat{x}`, left, top, CROSS, 1, opacity))
    table.insert(bars, bar(`tall{x}`, left, top, 1, CROSS, opacity))
  end

  return bars
end

-- A layer per row: the host drops what a node has past 256 children.
function M.draw(props: Props): UiNode
  local layers: { UiNode } = {}

  for i, line in lattice.lines(props.places, props.rows) do
    local bars = marks(props, line, i - 1)

    if #bars > 0 then
      table.insert(layers, stack.new(props.width, props.height, bars, `row{i}`))
    end
  end

  return stack.new(props.width, props.height, layers, "grid")
end

return table.freeze(M)
