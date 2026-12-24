--!strict
-- Column charts, side by side or stacked, rising from the baseline when they appear.

local axis = require("./axis.luau")
local cell = require("./cell.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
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
  look: looks.Look,
  state: interaction.State, -- columns are zero-based categories
  events: interaction.Events?,
  hasAxis: boolean,
}

type Plot = {
  width: number,
  height: number,
  step: number, -- width of one category
  hasValues: boolean, -- whether each column says what it is worth
  scale: axis.Scale,
  ticks: { plotlib.Tick },
  marks: { plotlib.Mark },
  bars: { [string]: UiNode }, -- the drawn columns by the series picked and pointed at
}

local COLUMN_SHARE, MAX_COLUMN = 0.66, 36
local GROUP_GAP, MIN_GROUP_STEP = 2, 6
local LABEL_ROOM = style.SPACE.md
local VALUE_MIN_STEP, VALUE_HEIGHT, VALUED_MIN_HEIGHT = 40, 16, 80
local TICK_HEIGHT = style.SPACE.xs
local DIMMED = 0.2
local INSET = style.SPACE.xs
local MAX_KEPT = 6
local MIN_TOOLTIP_HEIGHT = 60

local M = {}

local plots: { [Model]: { [string]: Plot } } = setmetatable({}, { __mode = "k" }) :: any

function M.color(model: Model, index: number, look: looks.Look): string
  local columns = model.columns
  local group = if columns then columns.groups[index] else nil

  return palette.series(index, if group then group.color else nil, model.colors, look.palette)
end

-- ── Building ────────────────────────────────────────────────────────────────

-- One label every few columns, so they never touch, each centered under its own column.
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

    if x >= -LABEL_ROOM / 2 and x + room <= width + LABEL_ROOM then
      table.insert(marks, { x = x, width = room, label = names[i] })
    end
  end

  return marks
end

-- One series alone gets the whole height.
local function scaleOf(model: Model, columns: ColumnsModel, focus: number?): axis.Scale
  local group = if focus then columns.groups[focus] else nil

  if group == nil or model.yFixedMax then
    return axis.scale(model)
  end

  local own = table.clone(model)
  own.unit = group.unit or model.unit
  own.yMin, own.yMax = 0, 0

  for _, value in group.values do
    own.yMin, own.yMax = math.min(own.yMin or 0, value), math.max(own.yMax or 0, value)
  end

  return axis.scale(own)
end

-- What one column adds up to above the zero line.
local function totalOf(columns: ColumnsModel, category: number, focus: number?): number
  local total = 0

  for g, group in columns.groups do
    if focus == nil or focus == g then
      total += math.max(0, group.values[category])
    end
  end

  return total
end

-- Lifts the top of the scale until the value of the tallest column fits above it.
local function withValueRoom(scale: axis.Scale, columns: ColumnsModel, focus: number?, height: number): axis.Scale
  local highest = scale.low

  for i in columns.names do
    highest = math.max(highest, totalOf(columns, i, focus))
  end

  local roomy = table.clone(scale)
  roomy.high = math.max(scale.high, scale.low + (highest - scale.low) * height / (height - style.text(VALUE_HEIGHT)))

  return roomy
end

local function buildPlot(props: Props, columns: ColumnsModel): Plot
  local model = props.model
  local scale = scaleOf(model, columns, props.state.focus)
  local height = props.height - (if props.hasAxis then plotlib.footer() else 0)

  local function toY(fraction: number): number
    return height * (1 - fraction)
  end

  local ticks = if props.hasAxis then plotlib.ticks(scale, model.unit, toY) else {}
  local width = props.width - plotlib.gutter(ticks)
  local step = (width - 2 * INSET) / #columns.names

  local isOnePerCategory = columns.isStacked or #columns.groups == 1 or props.state.focus ~= nil
  local hasRoom = step >= style.text(VALUE_MIN_STEP) and height >= VALUED_MIN_HEIGHT
  local hasValues = props.look.hasColumnValues and isOnePerCategory and hasRoom

  if hasValues then
    scale = withValueRoom(scale, columns, props.state.focus, height)
    ticks = if props.hasAxis then plotlib.ticks(scale, model.unit, toY) else {}
  end

  return {
    width = width,
    height = height,
    step = step,
    hasValues = hasValues,
    scale = scale,
    ticks = ticks,
    marks = if props.hasAxis then marksOf(columns.names, step, width) else {},
    bars = {},
  }
end

local function plotOf(props: Props, columns: ColumnsModel): Plot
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
    look.columnRadius,
    tostring(look.hasColumnValues),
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

  if count >= MAX_KEPT then
    table.clear(known)
  end

  plot = buildPlot(props, columns)
  known[key] = plot

  return plot
end

-- ── Columns ─────────────────────────────────────────────────────────────────

type Bar = {
  x: number,
  width: number,
  from: number,
  to: number,
  group: number,
  category: number,
  isEnd: boolean, -- the far end of the column, which is the rounded one
}

local function addBar(layers: { UiNode }, props: Props, plot: Plot, bar: Bar)
  local top = plot.height * (1 - plotlib.fractionOf(plot.scale, math.max(bar.from, bar.to)))
  local bottom = plot.height * (1 - plotlib.fractionOf(plot.scale, math.min(bar.from, bar.to)))
  local height = bottom - top

  if height <= 0 then
    return
  end

  -- A box rounds its four corners. The end of a column goes on under what comes before it, so only
  -- its far corners show: the next segment or the edge of the plot covers the others.
  local radius = if bar.isEnd then math.min(style.radius(props.look.columnRadius), bar.width / 3, height) else 0
  local isDown = bar.to < bar.from
  local isOnLine = bar.from == 0 and plot.scale.low < 0 -- the zero line is inside the plot
  local extra = if isOnLine then 0 else radius
  local hint = props.state.hint

  local node = ui.box({
    key = `bar{bar.category}.{bar.group}`,
    width = bar.width,
    height = math.max(1, height + extra),
    radius = radius,
    fill = M.color(props.model, bar.group, props.look),
    opacity = if hint == nil or hint == bar.group then 1 else DIMMED,
  })
  table.insert(layers, stack.at(bar.x, if isDown then top - extra else top, node))
end

local function stackedColumn(layers: { UiNode }, props: Props, plot: Plot, columns: ColumnsModel, i: number)
  local focus = props.state.focus
  local width = math.max(1, math.min(MAX_COLUMN, plot.step * COLUMN_SHARE))
  local x = INSET + (i - 0.5) * plot.step - width / 2
  local up, down = 0, 0
  local bars: { Bar } = {}
  local lastUp: Bar?, lastDown: Bar? = nil, nil

  for g, group in columns.groups do
    local value = group.values[i]

    if value == 0 or (focus ~= nil and focus ~= g) then
      continue
    end

    local from = if value > 0 then up else down
    local bar: Bar = { x = x, width = width, from = from, to = from + value, group = g, category = i, isEnd = false }
    table.insert(bars, bar)

    if value > 0 then
      up, lastUp = bar.to, bar
    else
      down, lastDown = bar.to, bar
    end
  end

  if lastUp then
    lastUp.isEnd = true
  end

  if lastDown then
    lastDown.isEnd = true
  end

  -- From the far end to the baseline, so that each segment covers the one after it.
  for b = #bars, 1, -1 do
    addBar(layers, props, plot, bars[b])
  end
end

local function sideBySide(layers: { UiNode }, props: Props, plot: Plot, columns: ColumnsModel, i: number)
  local focus = props.state.focus
  local count = if focus then 1 else #columns.groups
  local gap = if plot.step / count > MIN_GROUP_STEP then GROUP_GAP else 0
  local width = math.max(1, math.min(MAX_COLUMN, (plot.step * COLUMN_SHARE - gap * (count - 1)) / count))
  local left = INSET + (i - 0.5) * plot.step - (width * count + gap * (count - 1)) / 2

  for g, group in columns.groups do
    if focus ~= nil and focus ~= g then
      continue
    end

    local place = if focus then 0 else g - 1
    addBar(layers, props, plot, {
      x = left + place * (width + gap),
      width = width,
      from = 0,
      to = group.values[i],
      group = g,
      category = i,
      isEnd = true,
    })
  end
end

-- What a wide column is worth, written above it.
local function valueLabel(props: Props, plot: Plot, columns: ColumnsModel, i: number): UiNode
  local model = props.model
  local total = totalOf(columns, i, props.state.focus)
  local y = plot.height * (1 - plotlib.fractionOf(plot.scale, total)) - style.text(VALUE_HEIGHT)
  local label = cell.new(`label{i}`, plot.step, "center", {
    text = text.value(total, model.unit, model.decimals),
    fontSize = style.TYPE.mini,
    fontWeight = "medium",
    color = "on_surface_variant",
  }, style.text(VALUE_HEIGHT))

  return stack.at(INSET + (i - 1) * plot.step, math.max(0, y), label)
end

local function barsOf(props: Props, plot: Plot, columns: ColumnsModel): UiNode
  local key = tostring(props.state.hint)
  local known = plot.bars[key]

  if known then
    return known
  end

  local layers: { UiNode } = {}
  local draw = if columns.isStacked then stackedColumn else sideBySide

  for i in columns.names do
    draw(layers, props, plot, columns, i)

    if plot.hasValues then
      table.insert(layers, valueLabel(props, plot, columns, i))
    end
  end

  local node = stack.new(plot.width, plot.height, layers)
  plot.bars[key] = node

  return node
end

-- Short lines that tie each label to its column.
local function ticksOf(plot: Plot): { UiNode }
  local layers: { UiNode } = {}

  for i, mark in plot.marks do
    local box = ui.box({ key = `tick{i}`, width = style.BORDER, height = TICK_HEIGHT, fill = "outline_variant" })
    table.insert(layers, stack.at(mark.x + mark.width / 2, plot.height, box))
  end

  return layers
end

-- ── Pointer ─────────────────────────────────────────────────────────────────

local function readingsAt(props: Props, columns: ColumnsModel, category: number, pinned: number?): { plotlib.Reading }
  local readings: { plotlib.Reading } = {}
  local model, focus = props.model, props.state.focus

  for g, group in columns.groups do
    local value = group.values[category]

    if value ~= 0 and (focus == nil or focus == g) then
      table.insert(readings, {
        index = g,
        name = text.seriesName(group.name, g),
        value = value,
        label = text.value(value, group.unit or model.unit, model.decimals),
        color = M.color(model, g, props.look),
        change = if pinned then plotlib.change(group.values[pinned], value) else nil,
      })
    end
  end

  plotlib.sortReadings(readings)

  return readings
end

-- The segment of a stack at the height of the pointer.
local function segmentAt(props: Props, plot: Plot, columns: ColumnsModel, category: number): number?
  local y, focus = props.state.y, props.state.focus

  if y == nil or focus ~= nil or not columns.isStacked then
    return nil
  end

  local wanted = plot.scale.low + (1 - y) * (plot.scale.high - plot.scale.low)
  local up = 0

  for g, group in columns.groups do
    local value = math.max(0, group.values[category])

    if value > 0 and wanted >= up and wanted < up + value then
      return g
    end

    up += value
  end

  return nil
end

local function band(plot: Plot, category: number, isPinned: boolean): UiNode
  local box = ui.box({
    key = if isPinned then "pinned" else "band",
    width = plot.step,
    height = plot.height,
    radius = style.radius(style.RADIUS.sm),
    fill = if isPinned then "primary/0.12" else "on_surface/0.08",
  })

  return stack.at(INSET + (category - 1) * plot.step, 0, box)
end

local function tooltip(props: Props, plot: Plot, columns: ColumnsModel, category: number, pinned: number?): UiNode?
  local look = props.look

  if look.tooltip == "none" or plot.height < MIN_TOOLTIP_HEIGHT then
    return nil
  end

  local readings = readingsAt(props, columns, category, if pinned ~= category then pinned else nil)
  local nearest = segmentAt(props, plot, columns, category)

  if look.tooltip == "single" and nearest then
    for _, reading in readings do
      if reading.index == nearest then
        readings = { reading }
        break
      end
    end
  end

  return plotlib.tooltip({
    title = columns.names[category],
    readings = readings,
    nearest = nearest,
    x = INSET + (category - 0.5) * plot.step,
    plotWidth = plot.width,
    plotHeight = plot.height,
    hint = if pinned == category then noctalia.tr("card.pin_hint") else nil,
  })
end

-- A one-based category, or nil when the data no longer has it.
local function categoryOf(columns: ColumnsModel, place: number?): number?
  return if place and columns.names[place + 1] then place + 1 else nil
end

function M.draw(props: Props): UiNode
  local columns: ColumnsModel = props.model.columns or { names = {}, groups = {}, isStacked = false }
  local plot = plotOf(props, columns)
  local pointed, pinned = categoryOf(columns, props.state.column), categoryOf(columns, props.state.pin)
  local layers: { UiNode } = {}

  if pinned then
    table.insert(layers, band(plot, pinned, true))
  end

  if pointed and pointed ~= pinned then
    table.insert(layers, band(plot, pointed, false))
  end

  plotlib.append(layers, plotlib.grid(props.look, plot.ticks, plot.marks, plot.width, plot.height))
  plotlib.append(layers, ticksOf(plot))
  local rise = ui.row({
    key = "rise",
    width = plot.width,
    height = plot.height,
    align = "start",
    translateY = (1 - props.reveal) * plot.height,
  }, { barsOf(props, plot, columns) })
  table.insert(
    layers,
    ui.row({ key = "bars", width = plot.width, height = plot.height, clip = true, align = "start" }, { rise })
  )
  local read = pointed or pinned
  local values = if read then tooltip(props, plot, columns, read, pinned) else nil

  if values then
    table.insert(layers, values)
  end

  if props.events then
    local pointer = plotlib.pointer({
      width = plot.width,
      height = plot.height,
      steps = #columns.names,
      isCentered = true,
      state = props.state,
      events = props.events,
      placeOf = function(column)
        return column
      end,
    })

    table.insert(layers, pointer)
  end

  return stack.new(props.width, props.height, layers)
end

return table.freeze(M)
