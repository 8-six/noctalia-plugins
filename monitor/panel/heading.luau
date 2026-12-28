--!strict
-- The headings of the list: a click orders by one, and a drag moves its column.

local columns = require("../lib/columns.luau")
local menu = require("./menu.luau")
local motion = require("../shared/motion.luau")
local planedrag = require("../shared/planedrag.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")
local stack = require("../shared/stack.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Column = { id: rows.Column, x: number, width: number } -- on the plane of the list
export type Table = {
  name: Column,
  columns: { Column },
  width: number,
  widthOf: (id: columns.Id) -> number, -- with the gap after it
}

local HEIGHT, CHEVRON = 28, 12
local BUTTON, BUTTON_GLYPH = 22, 14
local SLACK = 4 -- pixels that a click can move
local WHEEL_MS = 10 -- between the two calls of a turn of the wheel, which no press is as short as
local HELD_OPACITY = 0.92
local SPRING = "column:"

-- Where the pointer was heard last. The wheel moves the area too, and has to be told from a press: by one from there, or
-- from wherever the area began, which is outside of the heading.
local heard: { [string]: { position: number, atMs: number, isWheel: boolean }? } = {}

local M = { SPRING = SPRING }

function M.height(): number
  return style.text(HEIGHT)
end

local function label(self: selections.Selection, column: Column, isAtEnd: boolean): UiNode
  local isActive = self.column == column.id
  local children = {
    text.quiet(noctalia.tr(`column.{column.id}`), {
      key = "label",
      color = if isActive then "on_surface" else nil,
      fontWeight = if isActive then "semibold" else "normal",
    }),
  }

  if isActive then
    local name = if self.isDescending then "chevron-down" else "chevron-up"
    table.insert(children, ui.glyph({ key = "order", name = name, size = CHEVRON, color = "on_surface" }))
  end

  return ui.row({
    key = `heading:{column.id}`,
    width = column.width,
    height = M.height(),
    paddingH = style.SPACE.sm,
    gap = style.GAP.mark,
    align = "center",
    justify = if isAtEnd then "end" else "start",
  }, children)
end

local function isWheel(column: Column, position: number): boolean
  local before = heard[column.id]
  local isOutside = position < column.x or position > column.x + column.width

  return isOutside or (before ~= nil and math.abs(position - before.position) == 1)
end

local function drag(self: selections.Selection, shape: Table, column: Column, position: number)
  local id = column.id :: columns.Id
  heard[id] = { position = position, atMs = noctalia.nowMs(), isWheel = isWheel(column, position) }
  local held = self.drag

  if held == nil then
    local order: { columns.Id } = {}

    for i, shown in shape.columns do
      order[i] = shown.id :: columns.Id
    end

    self.drag = { id = id, order = order, left = column.x, from = position, moved = 0, isMoving = false }
    return
  elseif held.id ~= id then
    return
  end

  held.moved = position - held.from
  held.isMoving = held.isMoving or math.abs(held.moved) > SLACK

  if not held.isMoving then
    return
  end

  local left = held.left + held.moved - shape.columns[1].x
  local index = columns.indexAt(held.order, id, shape.widthOf, left)

  if held.order[index] ~= id then
    held.order = columns.moved(held.order, id, index)
    self.revision += 1
  end

  self.host.onChange()
end

local function release(self: selections.Selection, id: columns.Id)
  local held, last = self.drag, heard[id]
  self.drag = nil

  if last and last.isWheel and noctalia.nowMs() - last.atMs <= WHEEL_MS then
    return
  elseif held and held.isMoving then
    selections.saveColumns(self, columns.reordered(selections.columnsOf(self), held.order))
  else
    selections.sortBy(self, id)
  end
end

local function area(self: selections.Selection, shape: Table, column: Column): UiNode
  local held = self.drag
  -- It stays where the drag began, or the pointer would lose it.
  local x = if held and held.id == column.id then held.left else column.x

  local node = planedrag.area({
    key = `area:{column.id}`,
    x = x,
    y = 0,
    width = column.width,
    height = M.height(),
    axis = "x",
    onMove = function(_axis, position)
      drag(self, shape, column, position)
    end,
    onRelease = function()
      release(self, column.id :: columns.Id)
    end,
  })

  return stack.at(x, 0, node)
end

-- A see-through mark over the column that moves, down to the last row.
local function mark(shape: Table, held: selections.Drag, height: number): UiNode
  local x, width = 0, 0

  for _, column in shape.columns do
    if column.id == held.id then
      x, width = column.x, column.width
    end
  end

  local box = ui.box({
    key = "mark",
    width = width,
    height = height,
    radius = style.radius(style.RADIUS.md),
    fill = "primary/0.1",
    border = "primary",
    borderWidth = 1,
  })

  return stack.at(x, 0, box)
end

local function button(self: selections.Selection, shape: Table): UiNode
  local node = ui.button({
    key = "columns",
    glyph = "dots-vertical",
    glyphSize = BUTTON_GLYPH,
    width = BUTTON,
    height = BUTTON,
    variant = "ghost",
    controlSize = "sm",
    tooltip = noctalia.tr("list.columns_hint"),
    onClick = self.host.onSetup,
    onRightClick = function()
      menu.columns(self)
    end,
  })

  return stack.at(shape.width - BUTTON, (M.height() - BUTTON) / 2, node)
end

-- The layers over a list of this height.
function M.layers(self: selections.Selection, shape: Table, height: number): { UiNode }
  local layers: { UiNode } = {}
  local held = if self.drag and self.drag.isMoving then self.drag else nil
  local animator = self.host.animator

  local name = label(self, shape.name, false)
  name.props.onClick = function()
    selections.sortBy(self, "name")
  end
  table.insert(layers, stack.at(shape.name.x, 0, name))

  if held then
    table.insert(layers, mark(shape, held, height))
  end

  for _, column in shape.columns do
    local node, key = label(self, column, true), `{SPRING}{column.id}`
    local x = motion.value(animator, key, column.x, motion.SPATIAL)

    if held and held.id == column.id then
      local last = shape.columns[#shape.columns]
      x = math.clamp(held.left + held.moved, shape.columns[1].x, last.x + last.width - column.width)
      motion.enter(animator, key, x, x, motion.SPATIAL)
      node.props.opacity, node.props.fill = HELD_OPACITY, "surface_container_high"
      node.props.radius = style.radius(style.RADIUS.md)
    end

    table.insert(layers, stack.at(x, 0, node))
  end

  for _, column in shape.columns do
    table.insert(layers, area(self, shape, column))
  end

  table.insert(layers, button(self, shape))

  return layers
end

return table.freeze(M)
