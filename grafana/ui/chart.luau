--!strict
-- The time chart: grid with values on the right, one line per run of samples (so gaps stay empty),
-- threshold lines, and what the pointer does: read, pin a moment, drag a range.

local axis = require("./axis.luau")
local frames = require("../lib/frames.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local palette = require("./palette.luau")
local plotlib = require("./plot.luau")
local stack = require("./stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local types = require("../lib/types.luau")

type Model = types.Model
type SeriesModel = types.SeriesModel

export type Props = {
  model: Model,
  width: number,
  height: number,
  reveal: number, -- 0..1, how much is drawn, from the left
  look: looks.Look,
  state: interaction.State,
  events: interaction.Events?, -- nil draws a chart that ignores the pointer
  moment: number?, -- where the pointer is in another card
  hasAxis: boolean,
}

type Line = { x: number, width: number, values: { number } }

-- What only changes with the data, the size or the series picked.
type Plot = {
  width: number,
  height: number,
  scale: axis.Scale,
  lines: { { Line } },
  ticks: { plotlib.Tick },
  moments: { plotlib.Mark },
  drawn: { [number]: UiNode }, -- the lines, by the series pointed at (0 for none)
}

local SPARK_WIDTH = 2
local DAY_MS = 86400000
local ANTIALIAS = 0.5
local MIN_PAD, MAX_PAD, PAD_EXTRA = 0.06, 0.18, 0.04 -- the host's own margin inside ui.graph
local TIME_LABEL_WIDTH, TIME_LABEL_ROOM = 72, 96
local DOT, HALO = 7, 15
local DIMMED = 0.18
local MAX_KEPT = 6 -- sizes kept for one model
-- ui.graph only draws curves: more samples in between make them look straight or stepped.
local EXTRA: { [string]: number } = { smooth = 1, linear = 4, step = 8 }
local MAX_SAMPLES = 1024
local MIN_POINT_STEP, POINT_EXTRA, MAX_POINTS = 7, 3, 160
local MIN_TOOLTIP_HEIGHT = 60

local M = {}

local plots: { [Model]: { [string]: Plot } } = setmetatable({}, { __mode = "k" }) :: any

-- ui.graph keeps a margin above and below its values; this is where it draws `fraction`.
local function drawnY(fraction: number, height: number, lineWidth: number): number
  local pad = (lineWidth / 2 + ANTIALIAS * 2 + 1) / height + PAD_EXTRA
  pad = math.min(MAX_PAD, math.max(pad, MIN_PAD))

  return height * (1 - (pad + fraction * (1 - 2 * pad)))
end

-- ── Building ────────────────────────────────────────────────────────────────

-- The samples as ui.graph needs them to draw the style.
local function styled(values: { number }, lineStyle: string): { number }
  local extra = math.max(1, math.min(EXTRA[lineStyle] or 1, MAX_SAMPLES // #values))

  if extra == 1 then
    return values
  end

  local result = table.create((#values - 1) * extra + 1) :: { number }

  for i = 1, #values - 1 do
    local rise = if lineStyle == "step" then 0 else (values[i + 1] - values[i]) / extra

    for j = 0, extra - 1 do
      table.insert(result, values[i] + rise * j)
    end
  end

  table.insert(result, values[#values])

  return result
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

  for _, time in axis.times(model.fromMs, model.toMs, math.max(2, width // style.text(TIME_LABEL_ROOM))) do
    local x = (time - model.fromMs) / span * width - style.text(TIME_LABEL_WIDTH) / 2

    if x >= 0 and x + style.text(TIME_LABEL_WIDTH) <= width then
      table.insert(moments, { x = x, width = style.text(TIME_LABEL_WIDTH), label = text.time(time, span) })
    end
  end

  return moments
end

-- A series shown alone gets the whole height.
local function scaleOf(model: Model, focus: number?): axis.Scale
  local series = if focus and model.series then model.series[focus] else nil

  if series == nil or series.min == nil or series.max == nil then
    return axis.scale(model)
  end

  local own = table.clone(model)
  own.unit = series.unit or model.unit

  if not model.yFixedMin then
    own.yMin = series.min
  end

  if not model.yFixedMax then
    own.yMax = series.max
  end

  return axis.scale(own)
end

local function buildPlot(props: Props): Plot
  local model, focus = props.model, props.state.focus
  local lineWidth = props.look.lineWidth
  local scale = scaleOf(model, focus)
  local height = props.height - (if props.hasAxis then plotlib.footer() else 0)

  local ticks = if props.hasAxis
    then plotlib.ticks(scale, model.unit, function(fraction)
      return drawnY(fraction, height, lineWidth)
    end)
    else {}

  local width = props.width - plotlib.gutter(ticks)
  local lines = {}

  for i, series in model.series or {} do
    lines[i] = if focus == nil or focus == i then linesOf(series, scale, model.buckets, width) else {}
  end

  return {
    width = width,
    height = height,
    scale = scale,
    lines = lines,
    ticks = ticks,
    moments = if props.hasAxis then timeLabels(model, width) else {},
    drawn = {},
  }
end

local function plotOf(props: Props): Plot
  local known = plots[props.model]

  if known == nil then
    known = {}
    plots[props.model] = known
  end

  local look = props.look
  local key = table.concat({
    props.width,
    props.height,
    tostring(props.hasAxis),
    props.state.focus or 0,
    look.lineStyle,
    look.lineWidth,
    look.fill,
    look.fillOpacity,
    tostring(look.hasPoints),
    look.palette,
    palette.stamp(),
    style.stamp(),
  }, ":")
  local plot = known[key]

  if plot then
    return plot
  end

  local count = 0

  for _ in known do
    count += 1
  end

  -- Dragging an edge goes through many sizes; they are not worth keeping.
  if count >= MAX_KEPT then
    table.clear(known)
  end

  plot = buildPlot(props)
  known[key] = plot

  return plot
end

function M.color(model: Model, index: number, look: looks.Look): string
  local series = model.series and model.series[index]
  return palette.series(index, if series then series.color else nil, model.colors, look.palette)
end

-- ── Lines ───────────────────────────────────────────────────────────────────

type Stroke = { index: number, color: string, opacity: number, fill: number }

local function strokeOf(props: Props, index: number, isAlone: boolean): Stroke
  local look, hint = props.look, props.state.hint
  local isLit = hint == nil or hint == index
  local isFilled = look.fill == "all" or (look.fill == "single" and (isAlone or hint == index))

  return {
    index = index,
    color = M.color(props.model, index, look),
    opacity = if isLit then 1 else DIMMED,
    fill = if isFilled then look.fillOpacity else 0,
  }
end

-- Marks on the samples, when they are far enough apart to be told from the line.
local function points(layers: { UiNode }, props: Props, plot: Plot, line: Line, stroke: Stroke, key: string)
  local step = plot.width / math.max(1, props.model.buckets - 1)

  if not props.look.hasPoints or step < MIN_POINT_STEP or #layers + #line.values > MAX_POINTS then
    return
  end

  for i, value in line.values do
    local y = drawnY(value, plot.height, props.look.lineWidth)
    local mark = plotlib.dot(line.x + (i - 1) * step, y, props.look.lineWidth + POINT_EXTRA, stroke.color, `{key}.{i}`)
    mark.props.opacity = stroke.opacity
    table.insert(layers, mark)
  end
end

-- Where a line stops for lack of data: rounded ends, and a shade over the hole when it stands alone.
local function gap(layers: { UiNode }, props: Props, plot: Plot, lines: { Line }, j: number, stroke: Stroke)
  local line, following = lines[j], lines[j + 1]

  if following == nil then
    return
  end

  local lineWidth = props.look.lineWidth
  local from = line.x + line.width

  if #plot.lines == 1 then
    local shade = ui.box({
      key = `gap{j}`,
      width = math.max(1, following.x - from),
      height = plot.height,
      fill = "on_surface/0.04",
    })
    table.insert(layers, stack.at(from, 0, shade))
  end

  local ends = { { from, line.values[#line.values] }, { following.x, following.values[1] } }

  for side, place in ends do
    local y = drawnY(place[2], plot.height, lineWidth)
    local mark = plotlib.dot(place[1], y, lineWidth + 1, stroke.color, `end{stroke.index}.{j}.{side}`)
    mark.props.opacity = stroke.opacity
    table.insert(layers, mark)
  end
end

local function seriesLines(layers: { UiNode }, props: Props, plot: Plot, stroke: Stroke)
  local lines, look = plot.lines[stroke.index], props.look

  for j, line in lines do
    local key = `line{stroke.index}.{j}`
    gap(layers, props, plot, lines, j, stroke)

    if #line.values < 2 then
      local y = drawnY(line.values[1], plot.height, look.lineWidth)
      local mark = plotlib.dot(line.x, y, look.lineWidth * 2, stroke.color, key)
      mark.props.opacity = stroke.opacity
      table.insert(layers, mark)
      continue
    end

    local graph = ui.graph({
      key = key,
      width = line.width,
      height = plot.height,
      values = styled(line.values, look.lineStyle),
      color = stroke.color,
      lineWidth = look.lineWidth,
      fillOpacity = stroke.fill,
      opacity = stroke.opacity,
    })
    table.insert(layers, stack.at(line.x, 0, graph))
    points(layers, props, plot, line, stroke, key)
  end
end

local function drawnLines(props: Props, plot: Plot): UiNode
  local key = props.state.hint or 0
  local known = plot.drawn[key]

  if known then
    return known
  end

  local layers: { UiNode } = {}
  local isAlone = #plot.lines == 1 or props.state.focus ~= nil

  for i in plot.lines do
    if i ~= props.state.hint then
      seriesLines(layers, props, plot, strokeOf(props, i, isAlone))
    end
  end

  -- The one pointed at goes on top.
  if plot.lines[key] then
    seriesLines(layers, props, plot, strokeOf(props, key, isAlone))
  end

  local node = stack.new(plot.width, plot.height, layers)
  plot.drawn[key] = node

  return node
end

-- The newest value of the series in evidence.
local function endDot(props: Props, plot: Plot): { UiNode }
  local index = props.state.focus or (if #plot.lines == 1 then 1 else nil)
  local lines = if index then plot.lines[index] else nil
  local last = if lines then lines[#lines] else nil

  if index == nil or last == nil or props.state.column ~= nil or props.reveal < 0.98 then
    return {}
  end

  local color = M.color(props.model, index, props.look)
  local x = math.min(last.x + last.width, plot.width - DOT / 2)
  local y = drawnY(last.values[#last.values], plot.height, props.look.lineWidth)

  return { plotlib.dot(x, y, HALO, palette.alpha(color, 0.25), "halo"), plotlib.dot(x, y, DOT, color, "end") }
end

-- ── Pointer ─────────────────────────────────────────────────────────────────

-- The values of a column. `pinned` is the column to compare them with.
local function readingsAt(props: Props, column: number, pinned: number?): { plotlib.Reading }
  local readings: { plotlib.Reading } = {}
  local model, focus = props.model, props.state.focus

  for i, series in model.series or {} do
    local value = if focus == nil or focus == i then frames.valueAt(series.segments, column) else nil

    if value then
      table.insert(readings, {
        index = i,
        name = text.seriesName(series.name, i),
        value = value,
        label = text.value(value, series.unit or model.unit, model.decimals),
        color = M.color(model, i, props.look),
        change = if pinned then plotlib.change(frames.valueAt(series.segments, pinned), value) else nil,
      })
    end
  end

  plotlib.sortReadings(readings)

  return readings
end

local function heightOf(props: Props, plot: Plot, value: number): number
  return drawnY(plotlib.fractionOf(plot.scale, value), plot.height, props.look.lineWidth)
end

local function nearestTo(props: Props, plot: Plot, readings: { plotlib.Reading }): number?
  local y = props.state.y
  local found: number? = nil
  local closest = math.huge

  if y == nil or #readings < 2 then
    return nil
  end

  for _, reading in readings do
    local distance = math.abs(heightOf(props, plot, reading.value) - y * plot.height)

    if distance < closest then
      found, closest = reading.index, distance
    end
  end

  return found
end

local function timeTitle(model: Model, column: number): string
  local span = model.toMs - model.fromMs
  local time = interaction.momentAt(model, column)

  return noctalia.formatTime(if span > DAY_MS then "%d/%m %H:%M" else "%H:%M", time // 1000)
end

local function onlyNearest(readings: { plotlib.Reading }, nearest: number?): { plotlib.Reading }
  for _, reading in readings do
    if reading.index == nearest then
      return { reading }
    end
  end

  return readings
end

-- The line, the dots and the values of one column. `pinned` is there when it is being compared.
local function readLayers(props: Props, plot: Plot, column: number, pinned: number?): { UiNode }
  local readings = readingsAt(props, column, if pinned ~= column then pinned else nil)

  if #readings == 0 then
    return {}
  end

  local x = column / math.max(1, props.model.buckets - 1) * plot.width
  local layers = if pinned == column then {} else { plotlib.cursor(x, plot.height, false) }
  local nearest = nearestTo(props, plot, readings)

  for _, reading in readings do
    local size = if reading.index == nearest then DOT + 2 else DOT
    local y = heightOf(props, plot, reading.value)
    table.insert(layers, plotlib.dot(x, y, size, reading.color, `reading{reading.index}`))
  end

  if props.look.tooltip == "none" or plot.height < MIN_TOOLTIP_HEIGHT then
    return layers
  end

  local shown = if props.look.tooltip == "single" then onlyNearest(readings, nearest) else readings
  local tooltip = plotlib.tooltip({
    title = timeTitle(props.model, column),
    readings = shown,
    nearest = nearest,
    x = x,
    plotWidth = plot.width,
    plotHeight = plot.height,
    hint = if pinned == column then noctalia.tr("card.pin_hint") else nil,
  })
  table.insert(layers, tooltip)

  return layers
end

local function pointerLayers(props: Props, plot: Plot): { UiNode }
  local model, state = props.model, props.state
  local steps = math.max(1, model.buckets - 1)
  local layers: { UiNode } = {}
  local pinned = if state.pin then interaction.columnAt(model, state.pin) else nil

  if state.from and state.to then
    local scale = plot.width / steps
    return { plotlib.selection(state.from * scale, state.to * scale, plot.height) }
  end

  if pinned then
    plotlib.append(layers, plotlib.pin(pinned / steps * plot.width, plot.height))
  end

  local column = state.column or pinned

  if column then
    plotlib.append(layers, readLayers(props, plot, column, pinned))
    return layers
  end

  local ghost = if props.moment then interaction.columnAt(model, props.moment) else nil

  if ghost then
    table.insert(layers, plotlib.cursor(ghost / steps * plot.width, plot.height, true))
  end

  return layers
end

local function controls(props: Props, plot: Plot, events: interaction.Events): { UiNode }
  local model = props.model

  local layers = {
    plotlib.pointer({
      width = plot.width,
      height = plot.height,
      steps = model.buckets,
      isCentered = false,
      state = props.state,
      events = events,
      placeOf = function(column)
        return interaction.momentAt(model, column)
      end,
    }),
  }

  local brush = if props.hasAxis then plotlib.brush(plot.width, model.buckets, events) else nil

  if brush then
    table.insert(layers, stack.at(0, plot.height, brush))
  end

  return layers
end

function M.draw(props: Props): UiNode
  local plot, look = plotOf(props), props.look
  local layers = plotlib.grid(look, plot.ticks, plot.moments, plot.width, plot.height)

  if look.hasThresholds then
    plotlib.append(
      layers,
      plotlib.thresholds(props.model, plot.scale, plot.width, function(fraction)
        return drawnY(fraction, plot.height, look.lineWidth)
      end)
    )
  end

  table.insert(
    layers,
    ui.row({
      key = "lines",
      width = math.max(1, plot.width * props.reveal),
      height = plot.height,
      visible = props.reveal > 0.01,
      clip = true,
      align = "start",
    }, { drawnLines(props, plot) })
  )
  plotlib.append(layers, endDot(props, plot))
  plotlib.append(layers, pointerLayers(props, plot))

  if props.events then
    plotlib.append(layers, controls(props, plot, props.events))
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
      lineWidth = SPARK_WIDTH,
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
