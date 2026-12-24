--!strict
-- Everything that is not a time chart: big numbers, rings, bars, tables and legends. Each function
-- fills exactly the box it is given, so cards in a row line up.

local cell = require("./cell.luau")
local chart = require("./chart.luau")
local motion = require("./motion.luau")
local palette = require("./palette.luau")
local stack = require("./stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")
local units = require("../lib/units.luau")

type Model = types.Model
type ItemModel = types.ItemModel

-- Turns a value into its animated self. `key` is local to the card.
export type Tween = (key: string, target: number, spec: motion.Spec) -> number

export type Box = { width: number, height: number, padding: number, tween: Tween, reveal: number }

local GAP = style.SPACE.md
local TILE_HEIGHT, TILE_WIDTH = 64, 150
local HERO_LINE, VALUE_LINE = 42, 28
local RING_MIN, RING_THICKNESS_RATIO = 64, 0.1
local RING_LABEL = 18
local ROW_HEIGHT, BAR_HEIGHT = 34, 8
local TABLE_ROW, TABLE_HEAD = 28, 24
local PERCENT_WIDTH = 46
local CHARACTER, MIN_COLUMN, MAX_COLUMN = 7, 6, 28
local SLICE_ROW, DONUT_THICKNESS_RATIO = 26, 0.13
local MAX_DONUT, MAX_DONUT_THICKNESS, MIN_ARC = 280, 24, 0.002
local MAX_SLICE_ROW, MAX_RING = 420, 260
local SMALL_CHANGE = 0.0005
local MAX_PERCENT = 999

local M = {}

-- The change over the period. Its color stays neutral: only you know if "up" is good.
function M.delta(first: number?, last: number?): UiNode?
  if first == nil or last == nil or first == 0 then
    return nil
  end

  local change = (last - first) / math.abs(first)
  local percent = math.min(math.abs(change) * 100, MAX_PERCENT)
  local isFlat = math.abs(change) < SMALL_CHANGE
  local glyph = if isFlat then "minus" elseif change > 0 then "arrow-up-right" else "arrow-down-right"

  return ui.row({
    key = "delta",
    gap = 3,
    align = "center",
    paddingH = 7,
    paddingV = 2,
    radius = style.FULL,
    fill = "on_surface/0.08",
    tooltip = noctalia.tr("card.delta_tip"),
  }, {
    ui.glyph({ name = glyph, size = 12, color = "on_surface_variant" }),
    ui.label({
      text = units.format(
        percent,
        { unit = "percent", decimals = if percent < 100 then 1 else 0, separator = text.separator() }
      ),
      fontSize = style.TYPE.caption,
      fontWeight = "medium",
      color = "on_surface_variant",
    }),
  })
end

-- A number with a smaller unit beside it, counting towards new values.
function M.number(
  value: number?,
  unit: string?,
  decimals: number?,
  color: string,
  size: number,
  tween: Tween,
  key: string
): UiNode
  local shown = if value then tween(key, value, motion.SLOW_EFFECT) else nil
  -- Digits follow the target, so the text does not change shape while it counts.
  local options = text.options(unit, decimals or (if value and value % 1 == 0 and shown ~= value then 0 else nil))
  local number, suffix = units.split(shown, options)
  local children = {
    ui.label({ key = "number", text = number, fontSize = size, fontWeight = "bold", color = color, maxLines = 1 }),
  }

  if suffix ~= "" then
    table.insert(
      children,
      ui.column({ key = "unit", paddingV = math.floor(size * 0.14) }, {
        ui.label({
          text = suffix,
          fontSize = math.max(style.TYPE.caption, size * 0.45),
          fontWeight = "medium",
          color = "on_surface_variant",
        }),
      })
    )
  end

  return ui.row({ key = "value", gap = 4, align = "end" }, children)
end

local function itemColor(model: Model, item: ItemModel, normal: string): string
  local step = thresholds.active(model.thresholds, item.value)
  return palette.threshold(if step then step.color else nil, model.colors, normal)
end

local function sparkOf(
  model: Model,
  item: ItemModel,
  width: number,
  height: number,
  reveal: number,
  color: string
): UiNode?
  local segments = item.segments

  if segments == nil or #segments == 0 then
    return nil
  end

  local low, high = math.huge, -math.huge

  for _, segment in segments do
    for _, value in segment.values do
      low, high = math.min(low, value), math.max(high, value)
    end
  end

  return chart.spark(segments, low, high, {
    width = width,
    height = height,
    buckets = model.buckets,
    color = color,
    reveal = reveal,
    fill = 0.28,
  })
end

local function itemName(item: ItemModel, index: number): string
  return text.seriesName(item.name, index)
end

-- One value: the number on top and its history from edge to edge below.
local function hero(model: Model, item: ItemModel, box: Box): UiNode
  local color = itemColor(model, item, "on_surface")
  local accent = if color == "on_surface" then "primary" else color
  local headline = {
    M.number(item.value, model.unit, model.decimals, color, style.TYPE.hero, box.tween, "stat1"),
  }
  local delta = M.delta(item.first, item.value)

  if delta then
    table.insert(headline, ui.column({ paddingV = 7 }, { delta }))
  end

  local layers: { UiNode } = {}
  local sparkHeight = box.height - HERO_LINE - 4
  local spark = if sparkHeight >= 24 then sparkOf(model, item, box.width, sparkHeight, box.reveal, accent) else nil

  if spark then
    table.insert(layers, stack.at(0, box.height - sparkHeight, spark))
  end

  local top = if spark then 0 else (box.height - HERO_LINE) / 2 - 4
  table.insert(layers, stack.at(box.padding, top, ui.row({ height = HERO_LINE, gap = GAP, align = "end" }, headline)))

  return stack.new(box.width, box.height, layers, "stat")
end

local function tile(model: Model, item: ItemModel, index: number, width: number, height: number, box: Box): UiNode
  local color = itemColor(model, item, "on_surface")
  return ui.column({
    key = `tile{index}`,
    width = width,
    height = height,
    gap = 2,
    justify = "center",
    paddingH = GAP,
    radius = style.radius(style.CORNER.sm, style.cornerScale()),
    fill = "on_surface/0.05",
  }, {
    ui.label({
      text = itemName(item, index),
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
      maxLines = 1,
      maxWidth = width - 2 * GAP,
    }),
    ui.row({ height = VALUE_LINE, align = "end" }, {
      M.number(item.value, model.unit, model.decimals, color, style.TYPE.value, box.tween, `stat{index}`),
    }),
  })
end

-- Items in equal cells, as many as fit.
local function grid(
  count: number,
  box: Box,
  cellWidth: number,
  cellHeight: number,
  draw: (index: number, width: number, height: number) -> UiNode
): UiNode
  local inner = box.width - 2 * box.padding
  local gap = style.SPACE.sm
  local columns = math.clamp((inner + gap) // (cellWidth + gap), 1, count)
  local rows = math.clamp(math.ceil(count / columns), 1, math.max(1, (box.height + gap) // (cellHeight + gap)))
  local width = (inner - (columns - 1) * gap) / columns
  -- A last row with room left shares it, instead of leaving a hole.
  local rest = count - (rows - 1) * columns
  local lastWidth = if rest > 0 and rest < columns then (inner - (rest - 1) * gap) / rest else width
  local height = (box.height - (rows - 1) * gap) / rows
  local lines = table.create(rows) :: { UiNode }

  for row = 1, rows do
    local cells: { UiNode } = {}

    for column = 1, columns do
      local index = (row - 1) * columns + column

      if index <= count then
        table.insert(cells, draw(index, if row == rows then lastWidth else width, height))
      end
    end

    table.insert(lines, ui.row({ key = `row{row}`, gap = gap }, cells))
  end

  return ui.column({ key = "cells", width = box.width, height = box.height, gap = gap, paddingH = box.padding }, lines)
end

function M.stat(model: Model, box: Box): UiNode
  local items = model.items or {}

  if #items == 1 then
    return hero(model, items[1], box)
  end

  return grid(#items, box, TILE_WIDTH, TILE_HEIGHT, function(index, width, height)
    return tile(model, items[index], index, width, math.min(height, 88), box)
  end)
end

local function share(item: ItemModel): number
  local low, high = item.lo or 0, item.hi or 100

  if item.value == nil or high <= low then
    return 0
  end

  return math.clamp((item.value - low) / (high - low), 0, 1)
end

local function ring(
  model: Model,
  item: ItemModel,
  index: number,
  width: number,
  height: number,
  box: Box,
  isNamed: boolean
): UiNode
  local size = math.min(width, height - (if isNamed then RING_LABEL else 0), MAX_RING)
  local color = itemColor(model, item, "primary")
  local progress = box.tween(`ring{index}`, share(item), motion.SLOW_EFFECT)
  local fontSize = math.clamp(math.floor(size * 0.2), 13, 30)
  local children = {
    stack.new(size, size, {
      ui.ring({
        width = size,
        height = size,
        progress = progress,
        fill = color,
        track = "on_surface/0.1",
        thickness = math.max(5, math.floor(size * RING_THICKNESS_RATIO)),
      }),
      ui.row({ width = size, height = size, align = "center", justify = "center" }, {
        M.number(item.value, model.unit, model.decimals, "on_surface", fontSize, box.tween, `gauge{index}`),
      }),
    }, "ring"),
  }

  if isNamed then
    table.insert(
      children,
      ui.label({
        key = "name",
        text = itemName(item, index),
        fontSize = style.TYPE.caption,
        color = "on_surface_variant",
        maxLines = 1,
        maxWidth = width,
        textAlign = "center",
      })
    )
  end

  return ui.column(
    { key = `cell{index}`, width = width, height = height, align = "center", justify = "center" },
    children
  )
end

function M.gauge(model: Model, box: Box): UiNode
  local items = model.items or {}
  local isNamed = #items > 1
  local size = if #items > 3 then RING_MIN + RING_LABEL else math.min(box.height, 110)

  return grid(#items, box, size, size, function(index, width, height)
    return ring(model, items[index], index, width, height, box, isNamed)
  end)
end

-- Where the first alarming threshold sits on the bar.
local function marker(model: Model, item: ItemModel): number?
  local low, high = item.lo or 0, item.hi or 100

  for _, step in model.thresholds or {} do
    local isAlarm = step.value ~= nil and thresholds.severityOf(step.color) >= thresholds.WARNING

    if isAlarm and step.value and step.value > low and step.value < high then
      return (step.value - low) / (high - low)
    end
  end

  return nil
end

local function bar(model: Model, item: ItemModel, index: number, width: number, box: Box): UiNode
  local color = itemColor(model, item, "primary")
  return ui.column({ key = `bar{index}`, width = width, height = ROW_HEIGHT, gap = 5, justify = "center" }, {
    ui.row({ gap = GAP, align = "center" }, {
      ui.label({
        text = itemName(item, index),
        fontSize = style.TYPE.label,
        color = "on_surface_variant",
        flexGrow = 1,
        maxLines = 1,
      }),
      ui.label({
        text = text.value(item.value, model.unit, model.decimals),
        fontSize = style.TYPE.label,
        fontWeight = "semibold",
        color = if color == "primary" then "on_surface" else color,
      }),
    }),
    ui.progress({
      width = width,
      height = BAR_HEIGHT,
      radius = BAR_HEIGHT / 2,
      progress = box.tween(`bar{index}`, share(item), motion.SLOW_EFFECT),
      fill = color,
      track = "on_surface/0.1",
      marker = marker(model, item),
      markerColor = "on_surface/0.5",
    }),
  })
end

local function moreLabel(count: number, key: string): UiNode
  return ui.label({
    key = "more",
    text = noctalia.tr(key, { count = count }),
    fontSize = style.TYPE.caption,
    color = "on_surface_variant",
  })
end

local function sliceRow(model: Model, item: ItemModel, index: number, total: number, width: number): UiNode
  local percent =
    units.format((item.value or 0) / total * 100, { unit = "percent", decimals = 1, separator = text.separator() })
  return ui.row({ key = `slice{index}`, width = width, height = SLICE_ROW, gap = style.SPACE.sm, align = "center" }, {
    ui.box({ width = 8, height = 8, radius = 4, fill = palette.series(index, item.color, model.colors) }),
    ui.label({
      text = itemName(item, index),
      fontSize = style.TYPE.label,
      color = "on_surface_variant",
      flexGrow = 1,
      maxLines = 1,
    }),
    ui.label({
      text = text.value(item.value, model.unit, model.decimals),
      fontSize = style.TYPE.label,
      fontWeight = "semibold",
      color = "on_surface",
    }),
    cell.new("percent", PERCENT_WIDTH, "end", {
      text = percent,
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
    }),
  })
end

-- The part of the circle for each item. A sliver keeps room for its rounded ends, at the expense of
-- the slices that can spare it.
local function arcs(items: { ItemModel }, total: number, smallest: number): { number }
  local parts = table.create(#items) :: { number }
  local fixed, free = 0, 0

  for i, item in items do
    local part = if total > 0 then math.max(0, item.value or 0) / total else 0

    if part > 0 and part < smallest then
      parts[i] = smallest
      fixed += smallest
    else
      parts[i] = part
      free += part
    end
  end

  for i, part in parts do
    if part > smallest and free > 0 then
      parts[i] = part * math.max(0, 1 - fixed) / free
    end
  end

  return parts
end

-- Rings of one slice each, turned to where the previous one ends.
local function donut(model: Model, items: { ItemModel }, total: number, size: number, reveal: number): UiNode
  local thickness = math.clamp(math.floor(size * DONUT_THICKNESS_RATIO), 8, MAX_DONUT_THICKNESS)
  -- Rounded ends reach half a thickness past the slice on each side.
  local gap = (thickness + 3) / (math.pi * (size - thickness))
  local layers: { UiNode } = {}
  local start = 0

  if total <= 0 then
    table.insert(
      layers,
      ui.ring({
        key = "none",
        width = size,
        height = size,
        thickness = thickness,
        progress = 0,
        track = "on_surface/0.1",
      })
    )
  end

  for i, part in arcs(items, total, gap + MIN_ARC) do
    if part > 0 then
      table.insert(
        layers,
        ui.ring({
          key = `slice{i}`,
          width = size,
          height = size,
          thickness = thickness,
          progress = if part >= 1 then reveal else (part - gap) * reveal,
          rotation = (start + gap / 2) * 360 * reveal,
          fill = palette.series(i, items[i].color, model.colors),
          track = "on_surface/0",
        })
      )
    end

    start += part
  end

  table.insert(
    layers,
    ui.row({ width = size, height = size, align = "center", justify = "center" }, {
      ui.label({
        text = text.value(total, model.unit, model.decimals),
        fontSize = math.clamp(size * 0.14, 12, 22),
        fontWeight = "bold",
        color = "on_surface",
      }),
    })
  )

  return stack.new(size, size, layers, "donut")
end

function M.pie(model: Model, box: Box): UiNode
  local items = table.clone(model.items or {})
  local total = 0

  for _, item in items do
    total += math.max(0, item.value or 0)
  end

  local size = math.min(box.height - 8, (box.width - 2 * box.padding) * 0.45, MAX_DONUT)
  local listWidth = math.min(MAX_SLICE_ROW, box.width - 2 * box.padding - size - style.SPACE.lg)
  local fits = math.max(1, box.height // SLICE_ROW)
  local shown = if #items > fits then fits - 1 else #items
  local rows: { UiNode } = {}

  for i = 1, math.max(1, shown) do
    table.insert(rows, sliceRow(model, items[i], i, math.max(total, 1e-9), listWidth))
  end

  if #items > shown then
    table.insert(rows, moreLabel(#items - #rows, "card.more"))
  end

  return ui.row({
    key = "pie",
    width = box.width,
    height = box.height,
    paddingH = box.padding,
    gap = style.SPACE.lg,
    align = "center",
    justify = if box.width > size + listWidth + 3 * box.padding then "center" else "start",
  }, {
    donut(model, items, total, size, box.reveal),
    ui.column({ width = listWidth }, rows),
  })
end

function M.bars(model: Model, box: Box): UiNode
  local items = model.items or {}
  local width = box.width - 2 * box.padding
  local fits = math.max(1, box.height // ROW_HEIGHT)
  local shown = if #items > fits then fits - 1 else #items
  local rows: { UiNode } = {}

  for i = 1, math.max(1, shown) do
    table.insert(rows, bar(model, items[i], i, width, box))
  end

  if #items > shown then
    table.insert(rows, moreLabel(#items - #rows, "card.more"))
  end

  return ui.column({
    key = "bars",
    width = box.width,
    height = box.height,
    paddingH = box.padding,
    justify = if #items >= fits - 1 then "space_between" else "start",
    gap = if #items >= fits - 1 then 0 else style.SPACE.sm,
  }, rows)
end

-- Widths that follow the longest cell of each column, sharing what is left.
local function columnWidths(source: types.TableModel, total: number): { number }
  local widths: { number } = {}
  local sum = 0

  for c, title in source.columns do
    local longest = #title

    for _, row in source.rows do
      longest = math.max(longest, utf8.len(row[c]) or #row[c])
    end

    widths[c] = math.clamp(longest, MIN_COLUMN, MAX_COLUMN) * CHARACTER + GAP
    sum += widths[c]
  end

  for c, width in widths do
    widths[c] = width * total / sum
  end

  return widths
end

local function tableRow(
  source: types.TableModel,
  cells: { string },
  widths: { number },
  isHead: boolean,
  key: string,
  colors: { [number]: string }?
): UiNode
  local labels: { UiNode } = {}

  for c, value in cells do
    local isNumber = source.numeric[c]
    table.insert(
      labels,
      cell.new(`cell{c}`, widths[c] - GAP, if isNumber then "end" else "start", {
        text = value,
        fontSize = if isHead then style.TYPE.caption else style.TYPE.label,
        fontWeight = if isNumber and not isHead then "semibold" else "normal",
        color = if isHead then "on_surface_variant" elseif colors then colors[c] or "on_surface" else "on_surface",
      })
    )
  end

  return ui.row({ key = key, height = if isHead then TABLE_HEAD else TABLE_ROW, gap = GAP, align = "center" }, labels)
end

local function rowColors(model: Model, row: number): { [number]: string }
  local colors = if model.table and model.table.colors then model.table.colors[row] else nil
  local result: { [number]: string } = {}

  for c, name in colors or {} do
    result[c] = if name == "" then "on_surface" else palette.threshold(name, model.colors, "on_surface")
  end

  return result
end

function M.table(model: Model, box: Box): UiNode
  local source: types.TableModel = model.table or { columns = {}, numeric = {}, rows = {}, total = 0 }
  local widths = columnWidths(source, box.width - 2 * box.padding + GAP)
  local hasHead = table.concat(source.columns) ~= ""
  local headHeight = if hasHead then TABLE_HEAD else 0
  local fits = math.max(1, (box.height - headHeight) // (TABLE_ROW + 1))
  local shown = if source.total > fits then fits - 1 else source.total
  local rows: { UiNode } = {}

  if hasHead then
    table.insert(rows, tableRow(source, source.columns, widths, true, "head"))
  end

  for r = 1, math.min(shown, #source.rows) do
    if #rows > 0 then
      table.insert(rows, ui.box({ key = `rule{r}`, height = 1, fill = "outline_variant/0.5" }))
    end

    table.insert(rows, tableRow(source, source.rows[r], widths, false, `row{r}`, rowColors(model, r)))
  end

  if source.total > shown then
    table.insert(
      rows,
      ui.row(
        { key = "rest", height = TABLE_ROW, align = "center" },
        { moreLabel(source.total - shown, "card.more_rows") }
      )
    )
  end

  return ui.column({ key = "table", width = box.width, height = box.height, paddingH = box.padding, gap = 0 }, rows)
end

return table.freeze(M)
