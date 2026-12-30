--!strict
-- The parts every chart shares: grid, values on the right, labels below, the tooltip and the pointer.

local axis = require("./axis.luau")
local cell = require("./cell.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local palette = require("./palette.luau")
local stack = require("../shared/stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local tokens = require("../shared/tokens.luau")
local types = require("../lib/types.luau")

export type Tick = { y: number, label: string }
export type Mark = { x: number, width: number, label: string }
export type Reading = { index: number, name: string, value: number, label: string, color: string, change: string? }

type TooltipProps = {
  title: string,
  readings: { Reading },
  nearest: number?, -- the series closest to the pointer
  x: number,
  plotWidth: number,
  plotHeight: number,
  hint: string?,
}

type PointerProps = {
  width: number,
  height: number,
  steps: number, -- how many columns there are
  isCentered: boolean, -- a column has a width, a sample does not
  state: interaction.State,
  events: interaction.Events,
  placeOf: (column: number) -> number, -- what a click on a column pins
}

local MAX_KEPT = 6 -- sizes kept for one model
-- Widths of characters by font size, on the wide side: the host does not measure text for a plugin.
local WIDE, NORMAL, NARROW = 0.96, 0.66, 0.34
local WIDE_CHARACTERS, NARROW_CHARACTERS = "[MWmw%%@]", "[ .,:;'|!ijlft%-]"
local LABEL_GAP = style.SPACE.md -- the dot at the end of a line reaches into it
local CAPTION_HEIGHT = 16 -- of a line of the smallest text
local MIN_TICK_DISTANCE = 18
local TOOLTIP_WIDTH, TOOLTIP_ROW = 200, 17
local TOOLTIP_PADDING, TOOLTIP_SIDE = style.SPACE.sm, style.SPACE.md
local SWATCH, SWATCH_HEIGHT = style.SPACE.sm, style.SPACE.xs
local CURSOR_GAP = style.SPACE.md
local Y_STEPS = 24 -- a finer position would draw again without showing anything new
local PIN_GLYPH = style.SPACE.md
local SLIDER_PADDING = 2 -- the host keeps this much on each side of a slider's track

local FOOTER = CAPTION_HEIGHT + style.SPACE.xs

local M = {}

-- `size` is of the smallest text unless it is given.
function M.textWidth(label: string, size: number?): number
  local _, wide = string.gsub(label, WIDE_CHARACTERS, "")
  local _, narrow = string.gsub(label, NARROW_CHARACTERS, "")
  local rest = (utf8.len(label) or #label) - wide - narrow

  return math.ceil((wide * WIDE + narrow * NARROW + rest * NORMAL) * style.text(size or tokens.TYPE.mini))
end

-- Room for the times or the names under the plot.
function M.footer(): number
  return style.text(FOOTER)
end

function M.fractionOf(scale: axis.Scale, value: number): number
  return math.clamp((value - scale.low) / (scale.high - scale.low), 0, 1)
end

-- Labeled ticks, dropping the ones that would touch. `toY` places a 0..1 fraction.
function M.ticks(scale: axis.Scale, unit: string?, toY: (number) -> number): { Tick }
  local ticks: { Tick } = {}
  local lastY = math.huge

  for _, value in scale.ticks do
    local y = toY(M.fractionOf(scale, value))

    if lastY - y >= style.text(MIN_TICK_DISTANCE) then
      table.insert(ticks, { y = y, label = text.value(value, unit, nil) })
      lastY = y
    end
  end

  return ticks
end

local function longestLabel(ticks: { Tick }): number
  local longest = 0

  for _, tick in ticks do
    longest = math.max(longest, M.textWidth(tick.label))
  end

  return longest
end

-- Room for the values at the right of the plot.
function M.gutter(ticks: { Tick }): number
  local longest = longestLabel(ticks)
  return if longest > 0 then longest + LABEL_GAP else 0
end

function M.append(target: { UiNode }, nodes: { UiNode })
  table.move(nodes, 1, #nodes, #target + 1, target)
end

function M.dot(x: number, y: number, size: number, color: string, key: string): UiNode
  local box = ui.box({ key = key, width = size, height = size, radius = size / 2, fill = color })
  return stack.at(x - size / 2, y - size / 2, box)
end

local function caption(key: string, label: string, width: number, align: "start" | "center" | "end"): UiNode
  local props: UiLabelProps = { text = label, fontSize = style.TYPE.mini, color = "on_surface_variant" }
  return cell.new(key, width, align, props, style.text(CAPTION_HEIGHT))
end

function M.grid(look: looks.Look, ticks: { Tick }, marks: { Mark }, plotWidth: number, plotHeight: number): { UiNode }
  local layers: { UiNode } = {}
  local room = longestLabel(ticks)

  for i, tick in ticks do
    if look.hasGrid then
      local fill = if i == 1 then "outline_variant/0.9" else "outline_variant/0.4"
      local line = ui.box({ key = `grid{i}`, width = plotWidth, height = style.LINE, fill = fill })
      table.insert(layers, stack.at(0, tick.y, line))
    end

    local y = math.clamp(
      tick.y - style.text(CAPTION_HEIGHT) / 2,
      -style.text(CAPTION_HEIGHT) / 2,
      plotHeight - style.text(CAPTION_HEIGHT) / 2
    )
    table.insert(layers, stack.at(plotWidth + LABEL_GAP, y, caption(`value{i}`, tick.label, room, "end")))
  end

  for i, mark in marks do
    table.insert(
      layers,
      stack.at(mark.x, plotHeight + style.SPACE.xs, caption(`mark{i}`, mark.label, mark.width, "center"))
    )
  end

  return layers
end

function M.thresholds(model: types.Model, scale: axis.Scale, width: number, toY: (number) -> number): { UiNode }
  local layers: { UiNode } = {}

  for i, step in model.thresholds or {} do
    local value = step.value

    if value == nil or value <= scale.low or value >= scale.high then
      continue
    end

    -- The whole region above the limit, so the line reads as a border and not as data.
    local color = palette.threshold(step.color, model.colors, "outline_variant")
    local y = toY(M.fractionOf(scale, value))
    local region = ui.box({ key = `region{i}`, width = width, height = y, fill = palette.alpha(color, 0.05) })
    local line = ui.box({ key = `threshold{i}`, width = width, height = style.LINE, fill = palette.alpha(color, 0.7) })
    table.insert(layers, stack.at(0, 0, region))
    table.insert(layers, stack.at(0, y, line))
  end

  return layers
end

local function readingRow(reading: Reading, i: number, isNearest: boolean): UiNode
  local children = {
    ui.box({ width = SWATCH, height = SWATCH_HEIGHT, radius = style.round(SWATCH_HEIGHT), fill = reading.color }),
    ui.label({
      text = reading.name,
      fontSize = style.TYPE.mini,
      fontWeight = if isNearest then "semibold" else "normal",
      color = if isNearest then "on_surface" else "on_surface_variant",
      flexGrow = 1,
      maxLines = 1,
    }),
    ui.label({ text = reading.label, fontSize = style.TYPE.mini, fontWeight = "semibold" }),
  }

  if reading.change then
    table.insert(
      children,
      ui.label({ text = reading.change, fontSize = style.TYPE.mini, color = "on_surface_variant" })
    )
  end

  return ui.row(
    { key = `reading{i}`, height = style.text(TOOLTIP_ROW), gap = style.SPACE.sm, align = "center" },
    children
  )
end

-- As many rows as the plot is tall; the rest is counted, never dropped in silence.
local function readingRows(props: TooltipProps): { UiNode }
  local extra = 1 + (if props.hint then 1 else 0)
  local fits = math.max(1, (props.plotHeight - 2 * TOOLTIP_PADDING) // style.text(TOOLTIP_ROW) - extra)
  local shown = if #props.readings > fits then math.max(1, fits - 1) else #props.readings
  local rows: { UiNode } = {}
  local isNearestShown = false

  for i = 1, shown do
    local reading = props.readings[i]
    local isNearest = reading.index == props.nearest
    isNearestShown = isNearestShown or isNearest
    rows[i] = readingRow(reading, i, isNearest)
  end

  if props.nearest and not isNearestShown then
    for _, reading in props.readings do
      if reading.index == props.nearest then
        rows[shown] = readingRow(reading, shown, true)
      end
    end
  end

  if #props.readings > shown then
    local rest = noctalia.tr("card.more", { count = #props.readings - shown })
    table.insert(rows, caption("more", rest, style.text(TOOLTIP_WIDTH) - 2 * TOOLTIP_SIDE, "start"))
  end

  return rows
end

-- The values under the pointer, on the side of the cursor that has room.
function M.tooltip(props: TooltipProps): UiNode
  local rows: { UiNode } = { caption("title", props.title, style.text(TOOLTIP_WIDTH) - 2 * TOOLTIP_SIDE, "start") }
  M.append(rows, readingRows(props))

  if props.hint then
    table.insert(rows, caption("hint", props.hint, style.text(TOOLTIP_WIDTH) - 2 * TOOLTIP_SIDE, "start"))
  end

  local left = if props.x > props.plotWidth / 2
    then props.x - style.text(TOOLTIP_WIDTH) - CURSOR_GAP
    else props.x + CURSOR_GAP
  local box = ui.column({
    key = "tooltip",
    width = style.text(TOOLTIP_WIDTH),
    gap = 0,
    paddingH = TOOLTIP_SIDE,
    paddingV = TOOLTIP_PADDING,
    radius = style.radius(style.RADIUS.md),
    fill = "surface_container_highest",
    border = "outline_variant",
  }, rows)

  return stack.at(math.max(0, left), 0, box)
end

function M.sortReadings(readings: { Reading })
  table.sort(readings, function(a: Reading, b: Reading)
    return a.value > b.value
  end)
end

-- "+12.5%" from one value to another, or nil when it means nothing.
function M.change(from: number?, to: number?): string?
  if from == nil or to == nil or from == 0 then
    return nil
  end

  local percent = (to - from) / math.abs(from) * 100

  return `{if percent >= 0 then "+" else "−"}{text.value(math.abs(percent), "percent", 1)}`
end

-- The mark of a column that a click fixed.
function M.pin(x: number, height: number): { UiNode }
  return {
    stack.at(x, 0, ui.box({ key = "pin", width = style.LINE, height = height, fill = "primary" })),
    stack.at(
      x - PIN_GLYPH / 2,
      height - PIN_GLYPH / 2,
      ui.box({
        key = "pin-foot",
        width = PIN_GLYPH,
        height = PIN_GLYPH,
        radius = PIN_GLYPH / 2,
        fill = "primary",
        border = "surface_container",
        borderWidth = style.THICK_BORDER,
      })
    ),
  }
end

-- An empty graph covers the plot only to hear the pointer. The row around it takes the click, at the
-- column the pointer was last seen on, because a graph takes none.
function M.pointer(props: PointerProps): UiNode
  local width, height, steps, events = props.width, props.height, props.steps, props.events
  local onPick = events.onPick

  local graph = ui.graph({
    key = "pointer",
    width = width,
    height = height,
    values = {},
    onPointerMove = function(x, y)
      local fraction = tonumber(x) or 0
      local column = if props.isCentered then fraction * steps - 0.5 else fraction * (steps - 1)
      local row = math.floor((tonumber(y) or 0) * Y_STEPS + 0.5) / Y_STEPS
      events.onPoint(math.clamp(math.floor(column + 0.5), 0, steps - 1), row)
    end,
    onPointerLeave = function()
      events.onPoint(nil, nil)
    end,
  })

  return ui.row({
    key = "press",
    width = width,
    height = height,
    align = "start",
    onClick = if onPick
      then function()
        local column = props.state.column

        if column then
          onPick(props.placeOf(column))
        end
      end
      else nil,
  }, { graph })
end

-- Dragging along the time axis picks a range. Only a slider reports a drag while it happens, so an
-- invisible one lies over the labels.
function M.brush(width: number, steps: number, events: interaction.Events): UiNode?
  local onBrush, onBrushEnd = events.onBrush, events.onBrushEnd

  if onBrush == nil or onBrushEnd == nil or steps < 2 then
    return nil
  end

  local slider = ui.slider({
    key = "range",
    controlSize = "md",
    flexGrow = 1, -- it ignores `width`
    min = 0,
    max = steps - 1,
    step = 1,
    opacity = 0,
    onChange = function(value)
      onBrush(tonumber(value) or 0)
    end,
    onDragEnd = onBrushEnd,
  })

  local track = ui.row({
    key = "track",
    width = width + 2 * SLIDER_PADDING,
    height = style.CONTROL.md,
    align = "start",
    translateX = -SLIDER_PADDING,
  }, { slider })

  return ui.row({ key = "brush", width = width, height = M.footer(), clip = true, align = "start" }, { track })
end

-- The range being dragged.
function M.selection(from: number, to: number, height: number): UiNode
  local left, right = math.min(from, to), math.max(from, to)
  local box = ui.box({
    key = "selection",
    width = math.max(1, right - left),
    height = height,
    fill = "primary/0.16",
    border = "primary/0.6",
  })

  return stack.at(left, 0, box)
end

-- The line under the pointer; a fainter one follows the pointer of another card.
function M.cursor(x: number, height: number, isGhost: boolean): UiNode
  local box = ui.box({
    key = if isGhost then "ghost" else "cursor",
    width = style.LINE,
    height = height,
    fill = if isGhost then "on_surface/0.18" else "on_surface/0.4",
  })

  return stack.at(x, 0, box)
end

-- The drawings kept for a model, with room for `key`. Dragging an edge goes through many sizes, which are
-- not worth keeping.
function M.kept<T>(drawings: { [types.Model]: { [string]: T? }? }, model: types.Model, key: string): { [string]: T? }
  local known: { [string]: T? } = drawings[model] or {}
  drawings[model] = known

  if known[key] ~= nil then
    return known
  end

  local count = 0

  for _ in known do
    count += 1
  end

  if count >= MAX_KEPT then
    table.clear(known)
  end

  return known
end

return table.freeze(M)
