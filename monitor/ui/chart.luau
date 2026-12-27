--!strict
-- The history of a value, as a line over its area or as columns. Points go from 0 to 1.

local histories = require("../lib/history.luau")
local meter = require("./meter.luau")
local style = require("./style.luau")

export type Chart = {
  key: string?,
  width: number,
  height: number,
  points: { number },
  color: UiColor,
  hasGrid: boolean?,
  isFromAbove: boolean?, -- grows downwards
  isRate: boolean?, -- its top is only a scale, so nothing is wrong there
}

local GRID_STEPS = 4
local LINE_WIDTH, THIN_LINE = 2, 1.5
local AREA = 0.16
local HALF_TURN = 180
local COLUMN_PITCH, COLUMN_RADIUS, COLUMN_MIN = 7, 1.5, 2

local M = {}

local function line(chart: Chart, offset: number): UiNode
  return ui.graph({
    key = "line",
    width = chart.width,
    height = chart.height,
    values = if chart.isFromAbove then histories.reversed(chart.points) else chart.points,
    color = chart.color,
    lineWidth = if chart.hasGrid then LINE_WIDTH else THIN_LINE,
    fillOpacity = AREA,
    rotation = if chart.isFromAbove then HALF_TURN else 0,
    translateX = offset,
  })
end

-- Each column is the highest of a few points, so that a short peak still shows.
local function columns(chart: Chart, offset: number): UiNode
  local size = math.max(math.ceil(#chart.points * COLUMN_PITCH / chart.width), 2)
  local count = #chart.points // size
  local width = (chart.width - (count - 1) * style.GAP.mark) / count
  local radius = style.softened(COLUMN_RADIUS)
  local nodes: { UiNode } = {}

  for i = 1, count do
    local highest = 0

    for k = (i - 1) * size + 1, i * size do
      highest = math.max(highest, chart.points[k])
    end

    nodes[i] = ui.box({
      width = width,
      height = math.max(math.round(highest * chart.height), COLUMN_MIN),
      radius = radius,
      fill = if chart.isRate then chart.color else meter.color(highest, chart.color),
    })
  end

  return ui.row({
    key = "columns",
    width = chart.width,
    height = chart.height,
    gap = style.GAP.mark,
    align = if chart.isFromAbove then "start" else "end",
    translateX = offset,
  }, nodes)
end

-- The grid and the graph are siblings, each moved back over the first: there is no container that stacks.
function M.draw(chart: Chart): UiNode
  local layers: { UiNode } = {}

  if chart.hasGrid then
    for step = 0, GRID_STEPS do
      table.insert(
        layers,
        ui.box({
          key = `grid{step}`,
          width = chart.width,
          height = 1,
          fill = if step == GRID_STEPS then "outline_variant/0.9" else "outline_variant/0.4",
          translateX = -#layers * chart.width,
          translateY = math.round((chart.height - 1) * step / GRID_STEPS),
        })
      )
    end
  end

  local offset = -#layers * chart.width
  table.insert(layers, if style.chart() == "columns" then columns(chart, offset) else line(chart, offset))

  return ui.row(
    { key = chart.key or "chart", width = chart.width, height = chart.height, align = "start", clip = true },
    layers
  )
end

-- Two directions on one scale: the first grows up from the line and the second down.
function M.mirrored(width: number, height: number, up: { number }, down: { number }, upPart: number): UiNode
  local scale = histories.scale(up, down)
  local above = math.round(height * upPart)

  return ui.column({ key = "mirrored" }, {
    M.draw({
      key = "up",
      width = width,
      height = above,
      points = histories.points(up, scale),
      color = style.color("received"),
      isRate = true,
    }),
    ui.box({ key = "axis", width = width, height = 1, fill = "outline_variant" }),
    M.draw({
      key = "down",
      width = width,
      height = height - above,
      points = histories.points(down, scale),
      color = style.color("sent"),
      isRate = true,
      isFromAbove = true,
    }),
  })
end

return table.freeze(M)
