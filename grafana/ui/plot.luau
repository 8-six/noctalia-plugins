--!strict
-- The parts every chart shares: dashed grid, values on the right, labels below and the tooltip.

local axis = require("./axis.luau")
local cell = require("./cell.luau")
local palette = require("./palette.luau")
local stack = require("./stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local types = require("../lib/types.luau")

export type Tick = { y: number, label: string }
export type Mark = { x: number, width: number, label: string }
export type Reading = { index: number, name: string, value: number, label: string, color: string }

local LABEL_CHARACTER, LABEL_GAP = 6.4, 10
local CAPTION_HEIGHT = 16
local MIN_TICK_DISTANCE = 18
local TOOLTIP_WIDTH, TOOLTIP_ROWS = 176, 7
local CURSOR_GAP = 12

local M = { FOOTER = 18 }

function M.textWidth(label: string): number
  return (utf8.len(label) or #label) * LABEL_CHARACTER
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

    if lastY - y >= MIN_TICK_DISTANCE then
      table.insert(ticks, { y = y, label = text.value(value, unit, nil) })
      lastY = y
    end
  end

  return ticks
end

-- Room for the values at the right of the plot.
function M.gutter(ticks: { Tick }): number
  local longest = 0

  for _, tick in ticks do
    longest = math.max(longest, M.textWidth(tick.label))
  end

  return if longest > 0 then math.ceil(longest) + LABEL_GAP + style.SPACE.md else 0
end

function M.append(target: { UiNode }, nodes: { UiNode })
  table.move(nodes, 1, #nodes, #target + 1, target)
end

function M.dot(x: number, y: number, size: number, color: string, key: string): UiNode
  local box = ui.box({ key = key, width = size, height = size, radius = size / 2, fill = color })
  return stack.at(x - size / 2, y - size / 2, box)
end

local function caption(key: string, label: string, width: number, align: "start" | "center"): UiNode
  local props: UiLabelProps = { text = label, fontSize = style.TYPE.caption, color = "on_surface_variant" }
  return cell.new(key, width, align, props, CAPTION_HEIGHT)
end

function M.grid(ticks: { Tick }, marks: { Mark }, plotWidth: number, plotHeight: number): { UiNode }
  local layers: { UiNode } = {}

  for i, tick in ticks do
    local line = ui.image({
      key = `grid{i}`,
      path = "assets/dash.png",
      width = plotWidth,
      height = 1,
      fit = "cover",
      opacity = 0.7,
    })
    table.insert(layers, stack.at(0, tick.y, line))
    local label = caption(`value{i}`, tick.label, M.textWidth(tick.label) + LABEL_GAP, "start")
    table.insert(layers, stack.at(plotWidth + LABEL_GAP, tick.y - 8, label))
  end

  for i, mark in marks do
    table.insert(layers, stack.at(mark.x, plotHeight + 2, caption(`mark{i}`, mark.label, mark.width, "center")))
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

    local color = palette.alpha(palette.threshold(step.color, model.colors, "outline_variant"), 0.55)
    local line = ui.box({ key = `threshold{i}`, width = width, height = 1, fill = color })
    table.insert(layers, stack.at(0, toY(M.fractionOf(scale, value)), line))
  end

  return layers
end

local function readingRow(reading: Reading, i: number): UiNode
  return ui.row({ key = `reading{i}`, gap = 6, align = "center" }, {
    ui.box({ width = 8, height = 8, radius = 4, fill = reading.color }),
    ui.label({
      text = reading.name,
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
      flexGrow = 1,
      maxLines = 1,
    }),
    ui.label({ text = reading.label, fontSize = style.TYPE.caption, fontWeight = "semibold", color = "on_surface" }),
  })
end

-- The values under the pointer, on the side of the cursor that has room.
function M.tooltip(title: string, readings: { Reading }, x: number, plotWidth: number): UiNode
  local rows: { UiNode } = { caption("title", title, TOOLTIP_WIDTH - 20, "start") }

  for i = 1, math.min(#readings, TOOLTIP_ROWS) do
    table.insert(rows, readingRow(readings[i], i))
  end

  local left = if x > plotWidth / 2 then x - TOOLTIP_WIDTH - CURSOR_GAP else x + CURSOR_GAP
  local box = ui.column({
    key = "tooltip",
    width = TOOLTIP_WIDTH,
    gap = 3,
    paddingH = 10,
    paddingV = 7,
    radius = style.radius(style.CORNER.sm, style.cornerScale()),
    fill = "surface_container_highest",
    border = "outline_variant",
    borderWidth = 1,
  }, rows)

  return stack.at(math.max(4, left), 0, box)
end

function M.sortReadings(readings: { Reading })
  table.sort(readings, function(a: Reading, b: Reading)
    return a.value > b.value
  end)
end

-- An empty graph covers the plot only to hear the pointer; it reports one of `steps` columns.
function M.pointer(width: number, height: number, steps: number, isCentered: boolean, onColumn: (number?) -> ()): UiNode
  return ui.graph({
    key = "pointer",
    width = width,
    height = height,
    values = {},
    onPointerMove = function(x)
      local fraction = tonumber(x) or 0
      local column = if isCentered then fraction * steps - 0.5 else fraction * (steps - 1)
      onColumn(math.clamp(math.floor(column + 0.5), 0, steps - 1))
    end,
    onPointerLeave = function()
      onColumn(nil)
    end,
  })
end

return table.freeze(M)
