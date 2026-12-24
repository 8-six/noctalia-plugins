--!strict
-- Column charts, side by side or stacked, rising from the baseline when they appear.

local axis = require("./axis.luau")
local palette = require("./palette.luau")
local plotlib = require("./plot.luau")
local stack = require("./stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local types = require("../lib/types.luau")

type Model = types.Model
type ColumnsModel = types.ColumnsModel

export type Props = {
  model: Model,
  width: number,
  height: number,
  reveal: number,
  focus: number?,
  column: number?, -- zero-based category under the pointer
  hasAxis: boolean,
  onColumn: ((column: number?) -> ())?,
}

type Plot = {
  width: number,
  height: number,
  step: number, -- width of one category
  scale: axis.Scale,
  ticks: { plotlib.Tick },
  marks: { plotlib.Mark },
  bars: { [string]: UiNode }, -- the drawn columns by focus
}

local COLUMN_SHARE, MAX_COLUMN = 0.72, 44
local GROUP_GAP, SEGMENT_GAP = 2, 1
local LABEL_ROOM = 12
local VALUE_MIN_STEP, VALUE_HEIGHT = 40, 16
local DIMMED = 0.2
local INSET = 8

local M = {}

local plots: { [Model]: { [string]: Plot } } = setmetatable({}, { __mode = "k" }) :: any

function M.color(model: Model, index: number): string
  local columns = model.columns
  local group = if columns then columns.groups[index] else nil

  return palette.series(index, if group then group.color else nil, model.colors)
end

-- One label every few columns, so they never touch.
local function marksOf(names: { string }, step: number, width: number): { plotlib.Mark }
  local longest = 0

  for _, name in names do
    longest = math.max(longest, plotlib.textWidth(name))
  end

  local room = math.min(longest + LABEL_ROOM, width / 2)
  local every = math.max(1, math.ceil(room / step))
  local marks: { plotlib.Mark } = {}

  for i = #names, 1, -every do
    local x = INSET + (i - 0.5) * step - room / 2

    if x >= 0 and x + room <= width + LABEL_ROOM then
      table.insert(marks, { x = x, width = room, label = names[i] })
    end
  end

  return marks
end

local function buildPlot(props: Props, columns: ColumnsModel): Plot
  local model = props.model
  local scale = axis.scale(model)
  local height = props.height - (if props.hasAxis then plotlib.FOOTER else 0)

  local ticks = if props.hasAxis
    then plotlib.ticks(scale, model.unit, function(fraction)
      return height * (1 - fraction)
    end)
    else {}

  local width = props.width - plotlib.gutter(ticks)
  local step = (width - 2 * INSET) / #columns.names

  return {
    width = width,
    height = height,
    step = step,
    scale = scale,
    ticks = ticks,
    marks = if props.hasAxis then marksOf(columns.names, step, width) else {},
    bars = {},
  }
end

local function plotOf(props: Props, columns: ColumnsModel): Plot
  local sizes = plots[props.model]

  if sizes == nil then
    sizes = {}
    plots[props.model] = sizes
  end

  local key = `{props.width}x{props.height}{props.hasAxis}`
  local plot = sizes[key] or buildPlot(props, columns)
  sizes[key] = plot

  return plot
end

type Bar = { x: number, width: number, from: number, to: number, group: number, category: number }

local function addBar(layers: { UiNode }, model: Model, plot: Plot, bar: Bar, focus: number?)
  local top = plot.height * (1 - plotlib.fractionOf(plot.scale, math.max(bar.from, bar.to)))
  local bottom = plot.height * (1 - plotlib.fractionOf(plot.scale, math.min(bar.from, bar.to)))
  local height = bottom - top

  if height <= 0 then
    return
  end

  local node = ui.box({
    key = `bar{bar.category}.{bar.group}`,
    width = bar.width,
    height = math.max(1, height - (if height > 3 then SEGMENT_GAP else 0)),
    radius = math.min(4, bar.width / 3, height / 2),
    fill = M.color(model, bar.group),
    opacity = if focus == nil or focus == bar.group then 1 else DIMMED,
  })
  table.insert(layers, stack.at(bar.x, top, node))
end

local function stackedColumn(
  layers: { UiNode },
  model: Model,
  plot: Plot,
  columns: ColumnsModel,
  i: number,
  focus: number?
)
  local width = math.min(MAX_COLUMN, plot.step * COLUMN_SHARE)
  local x = INSET + (i - 0.5) * plot.step - width / 2
  local up, down = 0, 0

  for g, group in columns.groups do
    local value = group.values[i]
    local from = if value >= 0 then up else down
    addBar(
      layers,
      model,
      plot,
      { x = x, width = width, from = from, to = from + value, group = g, category = i },
      focus
    )

    if value >= 0 then
      up += value
    else
      down += value
    end
  end
end

local function sideBySide(
  layers: { UiNode },
  model: Model,
  plot: Plot,
  columns: ColumnsModel,
  i: number,
  focus: number?
)
  local count = #columns.groups
  local gap = if plot.step / count > 6 then GROUP_GAP else 0
  local width = math.max(1, math.min(MAX_COLUMN, (plot.step * COLUMN_SHARE - gap * (count - 1)) / count))
  local left = INSET + (i - 0.5) * plot.step - (width * count + gap * (count - 1)) / 2

  for g, group in columns.groups do
    local x = left + (g - 1) * (width + gap)
    addBar(
      layers,
      model,
      plot,
      { x = x, width = width, from = 0, to = group.values[i], group = g, category = i },
      focus
    )
  end
end

-- What a wide column is worth, written above it.
local function valueLabel(model: Model, plot: Plot, columns: ColumnsModel, i: number): UiNode
  local total = 0

  for _, group in columns.groups do
    total += math.max(0, group.values[i])
  end

  local y = plot.height * (1 - plotlib.fractionOf(plot.scale, total)) - VALUE_HEIGHT
  local label = ui.label({
    key = `label{i}`,
    text = text.value(total, model.unit, model.decimals),
    width = plot.step,
    textAlign = "center",
    fontSize = style.TYPE.caption,
    fontWeight = "medium",
    color = "on_surface_variant",
    maxLines = 1,
  })

  return stack.at(INSET + (i - 1) * plot.step, math.max(0, y), label)
end

local function barsOf(props: Props, plot: Plot, columns: ColumnsModel): UiNode
  local key = tostring(props.focus)
  local known = plot.bars[key]

  if known then
    return known
  end

  local layers: { UiNode } = {}
  local draw = if columns.isStacked then stackedColumn else sideBySide
  local hasLabels = plot.step >= VALUE_MIN_STEP and (columns.isStacked or #columns.groups == 1)

  for i in columns.names do
    draw(layers, props.model, plot, columns, i, props.focus)

    if hasLabels and props.focus == nil then
      table.insert(layers, valueLabel(props.model, plot, columns, i))
    end
  end

  local node = stack.new(plot.width, plot.height, layers)
  plot.bars[key] = node

  return node
end

local function readingsAt(props: Props, columns: ColumnsModel, category: number): { plotlib.Reading }
  local readings: { plotlib.Reading } = {}
  local model = props.model

  for g, group in columns.groups do
    local value = group.values[category]

    if value ~= 0 and (props.focus == nil or props.focus == g) then
      table.insert(readings, {
        index = g,
        name = text.seriesName(group.name, g),
        value = value,
        label = text.value(value, group.unit or model.unit, model.decimals),
        color = M.color(model, g),
      })
    end
  end

  plotlib.sortReadings(readings)

  return readings
end

function M.draw(props: Props): UiNode
  local columns: ColumnsModel = props.model.columns or { names = {}, groups = {}, isStacked = false }
  local plot = plotOf(props, columns)
  local category = if props.column then props.column + 1 else nil
  local layers: { UiNode } = {}

  if category and columns.names[category] then
    local band = ui.box({ key = "band", width = plot.step, height = plot.height, radius = 4, fill = "on_surface/0.08" })
    table.insert(layers, stack.at(INSET + (category - 1) * plot.step, 0, band))
  end

  plotlib.append(layers, plotlib.grid(plot.ticks, plot.marks, plot.width, plot.height))
  local bars = barsOf(props, plot, columns)
  local rise = ui.row({
    key = "rise",
    width = plot.width,
    height = plot.height,
    align = "start",
    translateY = (1 - props.reveal) * plot.height,
  }, { bars })
  table.insert(
    layers,
    ui.row({ key = "bars", width = plot.width, height = plot.height, clip = true, align = "start" }, { rise })
  )

  if category and columns.names[category] and props.hasAxis then
    local x = INSET + (category - 0.5) * plot.step
    table.insert(layers, plotlib.tooltip(columns.names[category], readingsAt(props, columns, category), x, plot.width))
  end

  if props.onColumn then
    table.insert(layers, plotlib.pointer(plot.width, plot.height, #columns.names, true, props.onColumn))
  end

  return stack.new(props.width, props.height, layers)
end

return table.freeze(M)
