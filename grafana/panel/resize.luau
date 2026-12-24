--!strict
-- The edges of a card: the right one changes its width and the bottom one the height of its row.
--
-- Only ui.slider reports a drag while it happens. An invisible slider as long as the edge can travel
-- lies over the card, seen through a narrow window at the edge, so its value is where the pointer is.
--
-- The slider never gets a `value`: the host reports one set by the script as if the user had moved it.

local context = require("./context.luau")
local layout = require("../lib/layout.luau")
local palette = require("../ui/palette.luau")
local stack = require("../ui/stack.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

-- Where the card stands and how far its edges can go.
export type Edge = {
  id: string,
  row: layout.Row,
  index: number, -- in the row
  width: number,
  height: number,
  chrome: number, -- the part of the height that is not the body
  unit: number, -- pixels of one twelfth, with its gap
  gap: number,
}

local GRIP, GRIP_THICKNESS, GRIP_INSET = 28, style.SPACE.xs, 3
local HANDLE = 9 -- how close to the edge the pointer has to be
local MAX_HEIGHT = 1400
local SLIDER_HEIGHT, SLIDER_PADDING = style.CONTROL.md, 2 -- the host's own
local GRIP_OPACITY = 0.35
local WHEEL_REST_MS = 600

local M = {}

local function isSame(a: { [string]: number }, b: { [string]: number }): boolean
  for id, value in a do
    if b[id] ~= value then
      return false
    end
  end

  return true
end

local function unitsOf(row: layout.Row): { [string]: number }
  local units: { [string]: number } = {}

  for _, placed in row.cards do
    units[placed.card.id] = placed.units
  end

  return units
end

local function grab(self: Panel, edge: Edge, isWidth: boolean, offset: number): context.Sizing
  local sizing: context.Sizing = {
    id = edge.id,
    isWidth = isWidth,
    row = edge.row,
    offset = offset,
    draft = { units = {}, bodies = {} },
    final = { units = {}, bodies = {} },
    isPushing = false,
  }
  self.sizing = sizing

  return sizing
end

-- The drag of this edge, begun if the pointer is on it. The wheel moves a slider too, but from its last
-- value: then the edges step aside for a moment, so that the grid gets the wheel back.
local function holdOf(self: Panel, edge: Edge, isWidth: boolean, position: number): context.Sizing?
  local sizing = self.sizing

  if sizing then
    return if sizing.id == edge.id and sizing.isWidth == isWidth then sizing else nil
  end

  local size = if isWidth then edge.width else edge.height

  if math.abs(position - size) > 2 * HANDLE then
    self.edgesRestUntil = noctalia.nowMs() + WHEEL_REST_MS
    context.invalidate(self)

    return nil
  end

  return grab(self, edge, isWidth, position - size)
end

local function dragWidth(self: Panel, edge: Edge, position: number)
  local sizing = holdOf(self, edge, true, position)

  if sizing == nil then
    return
  end

  local wanted = (position - sizing.offset + edge.gap) / edge.unit
  local resized = layout.resizeWidth(sizing.row, edge.index, wanted)

  if isSame(resized.shown, sizing.draft.units) and isSame(resized.final, sizing.final.units) then
    return
  end

  sizing.draft.units, sizing.final.units = resized.shown, resized.final
  sizing.isPushing = resized.isPushing
  context.invalidate(self)
end

local function dragHeight(self: Panel, edge: Edge, position: number)
  local sizing = holdOf(self, edge, false, position)

  if sizing == nil then
    return
  end

  local body = layout.clampBody(position - sizing.offset - edge.chrome)
  local bodies: { [string]: number } = {}

  for _, placed in sizing.row.cards do
    bodies[placed.card.id] = body
  end

  if isSame(bodies, sizing.draft.bodies) then
    return
  end

  sizing.draft.bodies, sizing.final.bodies = bodies, bodies
  context.invalidate(self)
end

-- The new sizes stay on screen until the saved ones arrive.
local function release(self: Panel)
  local sizing = self.sizing

  if sizing == nil then
    return
  end

  local units = if isSame(sizing.final.units, unitsOf(sizing.row)) then {} else sizing.final.units
  local bodies = sizing.final.bodies

  if next(units) == nil and next(bodies) == nil then
    self.sizing = nil
    context.invalidate(self)

    return
  end

  sizing.draft, sizing.isPushing = sizing.final, false

  context.send(self, "layout.resize", { units = units, bodies = bodies, isWide = self.isExpanded }, function(reply)
    self.sizing = nil

    if not reply.ok then
      context.sayFailure(self, reply)
    end
  end)

  context.invalidate(self)
end

local function grip(x: number, y: number, width: number, height: number, opacity: number, isHeld: boolean): UiNode
  local box = ui.box({
    key = "grip",
    width = width,
    height = height,
    radius = style.round(GRIP_THICKNESS),
    fill = if isHeld then "primary" else palette.alpha("on_surface", GRIP_OPACITY),
    opacity = if isHeld then 1 else opacity,
  })

  return stack.at(x, y, box)
end

-- The host sizes a slider by the room it is given, and ignores its `width`.
local function slider(length: number, onChange: (number) -> (), onRelease: () -> ()): UiNode
  return ui.slider({
    key = "slider",
    flexGrow = 1,
    controlSize = "md",
    min = 0,
    max = length,
    step = 1,
    onChange = function(position)
      local at = tonumber(position)

      if at then
        onChange(at)
      end
    end,
    onDragEnd = onRelease,
  })
end

local function rightEdge(self: Panel, edge: Edge): UiNode
  local length = self.fullWidth -- always the same: a slider cut short would report a new value

  local track = ui.row({
    key = "track",
    width = length + 2 * SLIDER_PADDING,
    height = SLIDER_HEIGHT,
    align = "start",
    opacity = 0,
    scaleY = edge.height / SLIDER_HEIGHT,
    translateX = -SLIDER_PADDING - (edge.width - HANDLE),
    translateY = (edge.height - SLIDER_HEIGHT) / 2,
  }, {
    slider(length, function(position)
      dragWidth(self, edge, position)
    end, function()
      release(self)
    end),
  })

  local window = ui.row(
    { key = "right", width = HANDLE, height = edge.height, clip = true, align = "start" },
    { track }
  )

  return stack.at(edge.width - HANDLE, 0, window)
end

-- The same slider standing up: turned a quarter around its middle.
local function bottomEdge(self: Panel, edge: Edge): UiNode
  local length = MAX_HEIGHT + 2 * SLIDER_PADDING
  local width = edge.width - HANDLE -- the corner belongs to the right edge

  local track = ui.row({
    key = "track",
    width = length,
    height = SLIDER_HEIGHT,
    align = "start",
    opacity = 0,
    rotation = 90,
    scaleY = width / SLIDER_HEIGHT,
    translateX = (width - length) / 2,
    translateY = (length - SLIDER_HEIGHT) / 2 - SLIDER_PADDING - (edge.height - HANDLE),
  }, {
    slider(MAX_HEIGHT, function(position)
      dragHeight(self, edge, position)
    end, function()
      release(self)
    end),
  })

  local window = ui.row({ key = "bottom", width = width, height = HANDLE, clip = true, align = "start" }, { track })

  return stack.at(0, edge.height - HANDLE, window)
end

-- Puts the edges back after the wheel took them away. Returns true while they are gone.
function M.isResting(self: Panel): boolean
  if self.edgesRestUntil > 0 and noctalia.nowMs() >= self.edgesRestUntil then
    self.edgesRestUntil = 0
    context.invalidate(self)
  end

  return self.edgesRestUntil > 0
end

-- What lies over a card to change its size. `hover` shows the grips.
function M.layers(self: Panel, edge: Edge, hover: number): { UiNode }
  local sizing = self.sizing
  local isHeld = sizing ~= nil and sizing.id == edge.id
  local isWidthHeld = isHeld and sizing ~= nil and sizing.isWidth
  local x, y = edge.width - GRIP_INSET - GRIP_THICKNESS, edge.height - GRIP_INSET - GRIP_THICKNESS
  local right = grip(x, (edge.height - GRIP) / 2, GRIP_THICKNESS, GRIP, hover, isWidthHeld)
  local bottom = grip((edge.width - GRIP) / 2, y, GRIP, GRIP_THICKNESS, hover, isHeld and not isWidthHeld)
  right.props.key, bottom.props.key = "grip-right", "grip-bottom"

  if not isHeld and self.edgesRestUntil > 0 then
    return { right, bottom }
  end

  return { right, bottom, bottomEdge(self, edge), rightEdge(self, edge) }
end

return table.freeze(M)
