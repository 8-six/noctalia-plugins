--!strict
-- The time chart: dashed grid with values on the right, one line per run of samples (so gaps stay
-- empty), threshold lines, and a cursor with the values under the pointer.

local axis = require("./axis.luau")
local frames = require("../lib/frames.luau")
local palette = require("./palette.luau")
local plotlib = require("./plot.luau")
local stack = require("./stack.luau")
local text = require("./text.luau")
local types = require("../lib/types.luau")

type Model = types.Model
type SeriesModel = types.SeriesModel

export type Props = {
  model: Model,
  width: number,
  height: number,
  reveal: number, -- 0..1, how much is drawn, from the left
  focus: number?, -- the series the legend points at
  column: number?, -- the column under the pointer
  hasAxis: boolean,
  onColumn: ((column: number?) -> ())?,
}

type Line = { x: number, width: number, values: { number } }

-- What only changes with the data or the size.
type Plot = {
  width: number,
  height: number,
  scale: axis.Scale,
  lines: { { Line } },
  ticks: { plotlib.Tick },
  moments: { plotlib.Mark },
}

local LINE_WIDTH = 2
local DAY_MS = 86400000
local ANTIALIAS = 0.5
local MIN_PAD, MAX_PAD, PAD_EXTRA = 0.06, 0.18, 0.04 -- the host's own margin inside ui.graph
local TIME_LABEL_WIDTH, TIME_LABEL_ROOM = 72, 110
local DOT, HALO = 7, 15
local FILL_OPACITY, DIMMED = 0.24, 0.22

local M = {}

local plots: { [Model]: { [string]: Plot } } = setmetatable({}, { __mode = "k" }) :: any

-- ui.graph keeps a margin above and below its values; this is where it draws `fraction`.
local function drawnY(fraction: number, height: number): number
  local pad = (LINE_WIDTH / 2 + ANTIALIAS * 2 + 1) / height + PAD_EXTRA
  pad = math.min(MAX_PAD, math.max(pad, MIN_PAD))

  return height * (1 - (pad + fraction * (1 - 2 * pad)))
end

local function linesOf(series: SeriesModel, scale: axis.Scale, buckets: number, width: number): { Line }
  local step = width / math.max(1, buckets - 1)
  local lines = table.create(#series.segments) :: { Line }

  for _, segment in series.segments do
    local values = table.create(#segment.values) :: { number }

    for i, value in segment.values do
      values[i] = plotlib.fractionOf(scale, value)
    end

    table.insert(lines, { x = segment.at * step, width = (#values - 1) * step, values = values })
  end

  return lines
end

local function timeLabels(model: Model, width: number): { plotlib.Mark }
  local span = model.toMs - model.fromMs
  local moments: { plotlib.Mark } = {}

  for _, time in axis.times(model.fromMs, model.toMs, math.max(2, width // TIME_LABEL_ROOM)) do
    local x = (time - model.fromMs) / span * width - TIME_LABEL_WIDTH / 2

    if x >= 0 and x + TIME_LABEL_WIDTH <= width then
      table.insert(moments, { x = x, width = TIME_LABEL_WIDTH, label = text.time(time, span) })
    end
  end

  return moments
end

local function buildPlot(props: Props): Plot
  local model = props.model
  local scale = axis.scale(model)
  local height = props.height - (if props.hasAxis then plotlib.FOOTER else 0)

  local ticks = if props.hasAxis
    then plotlib.ticks(scale, model.unit, function(fraction)
      return drawnY(fraction, height)
    end)
    else {}

  local width = props.width - plotlib.gutter(ticks)
  local lines = {}

  for i, series in model.series or {} do
    lines[i] = linesOf(series, scale, model.buckets, width)
  end

  return {
    width = width,
    height = height,
    scale = scale,
    lines = lines,
    ticks = ticks,
    moments = if props.hasAxis then timeLabels(model, width) else {},
  }
end

local function plotOf(props: Props): Plot
  local sizes = plots[props.model]

  if sizes == nil then
    sizes = {}
    plots[props.model] = sizes
  end

  local key = `{props.width}x{props.height}{props.hasAxis}`
  local plot = sizes[key]

  if plot == nil then
    plot = buildPlot(props)
    sizes[key] = plot
  end

  return plot
end

function M.color(model: Model, index: number): string
  local series = model.series and model.series[index]
  return palette.series(index, if series then series.color else nil, model.colors)
end

local function seriesLayers(props: Props, plot: Plot): { UiNode }
  local layers: { UiNode } = {}
  local isSingle = #plot.lines == 1

  for i, lines in plot.lines do
    local isFocused = props.focus == i
    local color = M.color(props.model, i)
    local opacity = if props.focus == nil or isFocused then 1 else DIMMED

    for j, line in lines do
      local key = `line{i}.{j}`

      if #line.values < 2 then
        local mark = plotlib.dot(line.x, drawnY(line.values[1], plot.height), LINE_WIDTH * 2, color, key)
        mark.props.opacity = opacity
        table.insert(layers, mark)
        continue
      end

      local graph = ui.graph({
        key = key,
        width = line.width,
        height = plot.height,
        values = line.values,
        color = color,
        lineWidth = LINE_WIDTH,
        fillOpacity = if isSingle or isFocused then FILL_OPACITY else 0,
        opacity = opacity,
      })
      table.insert(layers, stack.at(line.x, 0, graph))
    end
  end

  return layers
end

-- The newest value of the series in evidence.
local function endDot(props: Props, plot: Plot): { UiNode }
  local index = props.focus or (if #plot.lines == 1 then 1 else nil)
  local lines = if index then plot.lines[index] else nil
  local last = if lines then lines[#lines] else nil

  if index == nil or last == nil or props.column ~= nil or props.reveal < 0.98 then
    return {}
  end

  local color = M.color(props.model, index)
  local x = math.min(last.x + last.width, plot.width - DOT / 2)
  local y = drawnY(last.values[#last.values], plot.height)

  return { plotlib.dot(x, y, HALO, palette.alpha(color, 0.25), "halo"), plotlib.dot(x, y, DOT, color, "end") }
end

local function readingsAt(props: Props, column: number): { plotlib.Reading }
  local readings: { plotlib.Reading } = {}
  local model = props.model

  for i, series in model.series or {} do
    local value = frames.valueAt(series.segments, column)

    if value and (props.focus == nil or props.focus == i) then
      table.insert(readings, {
        index = i,
        name = text.seriesName(series.name, i),
        value = value,
        label = text.value(value, series.unit or model.unit, model.decimals),
        color = M.color(model, i),
      })
    end
  end

  plotlib.sortReadings(readings)

  return readings
end

local function timeTitle(model: Model, column: number): string
  local span = model.toMs - model.fromMs
  local time = model.fromMs + column / math.max(1, model.buckets - 1) * span

  return noctalia.formatTime(if span > DAY_MS then "%d/%m %H:%M" else "%H:%M", time // 1000)
end

local function cursorLayers(props: Props, plot: Plot, column: number): { UiNode }
  local readings = readingsAt(props, column)

  if #readings == 0 then
    return {}
  end

  local x = column / math.max(1, props.model.buckets - 1) * plot.width
  local layers = {
    stack.at(x, 0, ui.box({ key = "cursor", width = 1, height = plot.height, fill = "outline_variant" })),
  }

  for _, reading in readings do
    local y = drawnY(plotlib.fractionOf(plot.scale, reading.value), plot.height)
    table.insert(layers, plotlib.dot(x, y, DOT, M.color(props.model, reading.index), `reading{reading.index}`))
  end

  if props.hasAxis then
    table.insert(layers, plotlib.tooltip(timeTitle(props.model, column), readings, x, plot.width))
  end

  return layers
end

-- An empty graph covers the plot only to hear the pointer.
function M.draw(props: Props): UiNode
  local plot = plotOf(props)
  local layers = plotlib.grid(plot.ticks, plot.moments, plot.width, plot.height)

  plotlib.append(
    layers,
    plotlib.thresholds(props.model, plot.scale, plot.width, function(fraction)
      return drawnY(fraction, plot.height)
    end)
  )

  local lines = stack.new(plot.width, plot.height, seriesLayers(props, plot))
  table.insert(
    layers,
    ui.row({
      key = "lines",
      width = math.max(1, plot.width * props.reveal),
      height = plot.height,
      visible = props.reveal > 0.01,
      clip = true,
      align = "start",
    }, { lines })
  )
  plotlib.append(layers, endDot(props, plot))

  if props.column then
    plotlib.append(layers, cursorLayers(props, plot, props.column))
  end

  if props.onColumn then
    table.insert(layers, plotlib.pointer(plot.width, plot.height, props.model.buckets, false, props.onColumn))
  end

  return stack.new(props.width, props.height, layers)
end

-- A line with no axis, scaled to its own values, for stats and rows.
function M.spark(
  segments: { types.Segment },
  low: number,
  high: number,
  props: {
    width: number,
    height: number,
    buckets: number,
    color: string,
    reveal: number,
    fill: number,
  }
): UiNode
  local range = if high > low then high - low else 1
  local step = props.width / math.max(1, props.buckets - 1)
  local layers: { UiNode } = {}

  for i, segment in segments do
    if #segment.values < 2 then
      continue
    end

    local values = table.create(#segment.values) :: { number }

    for j, value in segment.values do
      values[j] = if high > low then math.clamp((value - low) / range, 0, 1) else 0.5
    end

    local graph = ui.graph({
      key = `spark{i}`,
      width = (#values - 1) * step,
      height = props.height,
      values = values,
      color = props.color,
      lineWidth = LINE_WIDTH,
      fillOpacity = props.fill,
    })
    table.insert(layers, stack.at(segment.at * step, 0, graph))
  end

  return ui.row({
    key = "spark",
    width = math.max(1, props.width * props.reveal),
    height = props.height,
    clip = true,
    align = "start",
  }, {
    stack.new(props.width, props.height, layers),
  })
end

return table.freeze(M)
