--!strict
-- Everything that is not a time chart: big numbers, rings, bars and tables. Each function
-- fills exactly the box it is given, so cards in a row line up.

local cell = require("./cell.luau")
local chart = require("./chart.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local meter = require("./meter.luau")
local motion = require("../shared/motion.luau")
local palette = require("./palette.luau")
local stack = require("../shared/stack.luau")
local style = require("./style.luau")
local tables = require("../lib/tables.luau")
local text = require("./text.luau")
local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")
local units = require("../lib/units.luau")

type Model = types.Model
type ItemModel = types.ItemModel

-- Turns a value into its animated self. `key` is local to the card.
export type Tween = (key: string, target: number, spec: motion.Spec) -> number

export type Box = {
  width: number,
  height: number,
  padding: number,
  tween: Tween,
  reveal: number,
  look: looks.Look,
  state: interaction.State,
  events: interaction.Events?,
}

type TableRow = {
  key: string,
  cells: { string },
  height: number,
  isHead: boolean,
  colors: { [number]: string? }?,
}

local GAP = style.SPACE.md
local TILE_HEIGHT, TILE_WIDTH, MAX_TILE_HEIGHT = 58, 104, 120
local TILE_TEXT = 48 -- the name and the value of a tile
local MIN_SPARK, SPARK_FILL = 22, 0.16
local HERO_LINE, VALUE_LINE = 28, 28
local RING_MIN, RING_THICKNESS_RATIO = 64, 0.1
local RING_LABEL, LIMITS_MIN = 18, 100 -- in a smaller arc the limits would touch it
-- An arc leaves the bottom quarter of the circle open.
local ARC_SHARE, ARC_START = 0.75, 225
local BAND_THICKNESS, BAND_SPACE, BAND_GAP = 3, 4, 0.012
local ROW_HEIGHT, BAR_HEIGHT, MAX_BAR_GAP = 34, 10, 28
local TABLE_ROW, MAX_TABLE_ROW, TABLE_HEAD, REST_HEIGHT = 28, 36, 28, 16
local PERCENT_WIDTH = 46
local CHARACTER, MIN_COLUMN, MAX_COLUMN = 7, 6, 28
local MORE_HEIGHT = 14 -- the line that counts what does not fit
local SLICE_ROW, SLICE_VALUE_WIDTH = 28, 224 -- a narrower list shows only the percentage
local DONUT_SHARE, DONUT_THICKNESS_RATIO = 0.42, 0.15
local MAX_DONUT, MAX_DONUT_THICKNESS = 280, 30
local MIN_ARC = 0.004
local UNDERLAP = 3 -- round ends that a slice hides under the one before it
local FADED = 0.72 -- how far the other slices move to the color of the card
local SHARE_BAR_HEIGHT, SHARE_BAR_GAP = 20, 2
local MIN_LIST, MAX_SLICE_ROW, MAX_RING = 156, 420, 260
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
    gap = style.SPACE.xs,
    align = "center",
    tooltip = noctalia.tr("card.delta_tip"),
  }, {
    ui.glyph({ name = glyph, size = style.GLYPH.xs, color = "on_surface_variant" }),
    ui.label({
      text = units.format(
        percent,
        { unit = "percent", decimals = if percent < 100 then 1 else 0, separator = units.separator() }
      ),
      fontSize = style.TYPE.dense,
      color = "on_surface_variant",
    }),
  })
end

-- A number with its unit, counting towards new values.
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

  return ui.label({
    key = "number",
    text = units.format(shown, options),
    fontSize = size,
    fontWeight = "bold",
    color = color,
    maxLines = 1,
  })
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
  color: string,
  look: looks.Look
): UiNode?
  local segments = item.segments

  if segments == nil or #segments == 0 then
    return nil
  end

  return chart.spark(segments, {
    width = width,
    height = height,
    buckets = model.buckets,
    color = color,
    reveal = reveal,
    fill = SPARK_FILL,
    kind = look.chart,
  })
end

-- One value: the number on top and its history below, on a base line.
local function hero(model: Model, item: ItemModel, box: Box): UiNode
  local color = itemColor(model, item, "on_surface")
  local accent = if color == "on_surface" then palette.accent(box.look.palette) else color
  local inner = box.width - 2 * box.padding
  local headline = {
    M.number(item.value, model.unit, model.decimals, color, style.TYPE.header, box.tween, "stat1"),
  }
  local delta = if box.look.hasDelta then M.delta(item.first, item.value) else nil

  if delta then
    table.insert(headline, delta)
  end

  local layers: { UiNode } = {}
  local sparkHeight = box.height - style.text(HERO_LINE) - style.SPACE.sm
  local hasRoom = box.look.hasSpark and sparkHeight >= MIN_SPARK
  local spark = if hasRoom then sparkOf(model, item, inner, sparkHeight, box.reveal, accent, box.look) else nil

  if spark then
    local base = ui.box({ key = "base", width = inner, height = style.LINE, fill = "outline_variant/0.6" })
    table.insert(layers, stack.at(box.padding, box.height - 1, base))
    table.insert(layers, stack.at(box.padding, box.height - sparkHeight, spark))
  end

  local top = if spark then 0 else (box.height - style.text(HERO_LINE)) / 2 - 4
  local row = ui.row({ key = "value", height = style.text(HERO_LINE), gap = GAP, align = "center" }, headline)
  table.insert(layers, stack.at(box.padding, top, row))

  return stack.new(box.width, box.height, layers, "stat")
end

local function itemName(item: ItemModel, index: number): string
  return text.seriesName(item.name, index)
end

-- One of several values, with its history below.
local function tile(model: Model, item: ItemModel, index: number, width: number, height: number, box: Box): UiNode
  local color = itemColor(model, item, "on_surface")
  local accent = if color == "on_surface" then palette.accent(box.look.palette) else color
  local sparkHeight = height - style.text(TILE_TEXT)
  local spark = if box.look.hasSpark and sparkHeight >= MIN_SPARK
    then sparkOf(model, item, width, sparkHeight - GAP, box.reveal, accent, box.look)
    else nil
  local layers: { UiNode } = {}

  if spark then
    table.insert(layers, stack.at(0, height - sparkHeight, spark))
  end

  local label = ui.label({
    text = itemName(item, index),
    fontSize = style.TYPE.dense,
    color = "on_surface_variant",
    maxLines = 1,
    maxWidth = width,
  })
  local value = ui.row({ height = style.text(VALUE_LINE), align = "end" }, {
    M.number(item.value, model.unit, model.decimals, color, style.TYPE.header, box.tween, `stat{index}`),
  })
  local hasRoomBelow = spark ~= nil
  local words = ui.column({
    key = "text",
    width = width,
    height = if hasRoomBelow then style.text(TILE_TEXT) + style.SPACE.sm else height,
    gap = 0,
    justify = "center",
    align = "start",
  }, { label, value })
  table.insert(layers, words)

  return ui.row({
    key = `tile{index}`,
    width = width,
    height = height,
    align = "start",
    clip = true,
  }, { stack.new(width, height, layers) })
end

-- How many columns make full rows, or as many as fit when nothing does.
local function evenColumns(count: number, most: number, maxRows: number): number
  for columns = math.min(most, count), 1, -1 do
    if count % columns == 0 and count / columns <= maxRows then
      return columns
    end
  end

  return math.min(most, count)
end

local function moreLabel(count: number, key: string): UiNode
  return ui.label({
    key = "more",
    text = noctalia.tr(key, { count = count }),
    fontSize = style.TYPE.mini,
    color = "on_surface_variant",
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
  local gap = GAP
  local maxRows = math.max(1, (box.height + gap) // (cellHeight + gap))
  local columns = evenColumns(count, math.max(1, (inner + gap) // (cellWidth + gap)), maxRows)
  local rows = math.clamp(math.ceil(count / columns), 1, maxRows)
  local width = (inner - (columns - 1) * gap) / columns
  local hidden = math.max(0, count - rows * columns)
  local room = if hidden > 0 then box.height - style.text(MORE_HEIGHT) - gap else box.height
  -- A last row with room left shares it, instead of leaving a hole.
  local rest = count - (rows - 1) * columns
  local lastWidth = if rest > 0 and rest < columns then (inner - (rest - 1) * gap) / rest else width
  local height = (room - (rows - 1) * gap) / rows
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

  if hidden > 0 then
    table.insert(lines, moreLabel(hidden, "card.more"))
  end

  return ui.column({ key = "cells", width = box.width, height = box.height, gap = gap, paddingH = box.padding }, lines)
end

function M.stat(model: Model, box: Box): UiNode
  local items = model.items or {}

  if #items == 1 then
    return hero(model, items[1], box)
  end

  return grid(#items, box, style.text(TILE_WIDTH), style.text(TILE_HEIGHT), function(index, width, height)
    -- Without a history to draw, a tall tile would be mostly empty.
    local segments: { types.Segment } = items[index].segments or {}
    local hasHistory = box.look.hasSpark and #segments > 0
    local shown = if hasHistory then height else math.min(height, MAX_TILE_HEIGHT)

    return tile(model, items[index], index, width, shown, box)
  end)
end

local function share(item: ItemModel): number
  local low, high = item.lo or 0, item.hi or 100

  if item.value == nil or high <= low then
    return 0
  end

  return math.clamp((item.value - low) / (high - low), 0, 1)
end

-- Where the first alarming threshold sits on the scale, and its color.
local function limitOf(model: Model, item: ItemModel): meter.Limit?
  local low, high = item.lo or 0, item.hi or 100

  for _, step in model.thresholds or {} do
    local isAlarm = step.value ~= nil and thresholds.severityOf(step.color) >= thresholds.WARNING

    if isAlarm and step.value and step.value > low and step.value < high then
      return {
        from = (step.value - low) / (high - low),
        color = palette.threshold(step.color, model.colors, "on_surface"),
      }
    end
  end

  return nil
end

-- The threshold colors around the gauge, each over the part of the scale it holds.
local function bands(layers: { UiNode }, model: Model, item: ItemModel, size: number, sweep: number, box: Box)
  local start = if box.look.gauge == "arc" then ARC_START else 0
  local accent = palette.accent(box.look.palette)
  local low, high = item.lo or 0, item.hi or 100
  local steps = model.thresholds or {}

  if #steps < 2 or high <= low then
    return
  end

  for i, step in steps do
    local following = steps[i + 1]
    local from = math.clamp(((step.value or low) - low) / (high - low), 0, 1)
    local limit: number? = if following then following.value else nil
    local to = if limit then math.clamp((limit - low) / (high - low), 0, 1) else 1
    local length = (to - from) * sweep - BAND_GAP

    if length <= 0 then
      continue
    end

    table.insert(
      layers,
      ui.ring({
        key = `band{i}`,
        width = size,
        height = size,
        thickness = BAND_THICKNESS,
        progress = length,
        rotation = start + (from * sweep + BAND_GAP / 2) * 360,
        fill = palette.alpha(palette.threshold(step.color, model.colors, accent), 0.75),
        track = "on_surface/0",
      })
    )
  end
end

-- The ends of the scale, under the two tips of the arc.
local function limits(layers: { UiNode }, model: Model, item: ItemModel, size: number)
  local half = size / 2
  local ends = { { "start", item.lo or 0 }, { "end", item.hi or 100 } }

  for i, limit in ends :: any do
    local label = cell.new(`limit{i}`, half, if i == 1 then "start" else "end", {
      text = text.value(limit[2], model.unit, nil),
      fontSize = style.TYPE.mini,
      color = "on_surface_variant",
    })
    table.insert(layers, stack.at((i - 1) * half, size - style.text(RING_LABEL), label))
  end
end

local function dial(model: Model, item: ItemModel, index: number, size: number, box: Box, hasLimits: boolean): UiNode
  local isArc = box.look.gauge == "arc"
  local sweep, start = if isArc then ARC_SHARE else 1, if isArc then ARC_START else 0
  local accent = palette.accent(box.look.palette)
  local color = itemColor(model, item, accent)
  local progress = box.tween(`ring{index}`, share(item), motion.SLOW_EFFECT)
  local hasBands = box.look.hasThresholds and size >= RING_MIN and #(model.thresholds or {}) > 1
  local inner = if hasBands then size - 2 * (BAND_THICKNESS + BAND_SPACE) else size
  local offset = (size - inner) / 2
  local layers: { UiNode } = {}

  if hasBands then
    bands(layers, model, item, size, sweep, box)
  end

  local function part(key: string, amount: number, fill: string): UiNode
    local ring = ui.ring({
      key = key,
      width = inner,
      height = inner,
      thickness = math.max(5, math.floor(inner * RING_THICKNESS_RATIO)),
      progress = amount,
      rotation = start,
      fill = fill,
      track = "on_surface/0",
    })

    return stack.at(offset, offset, ring)
  end

  table.insert(layers, part("track", sweep, "on_surface/0.1"))
  table.insert(layers, part("value", progress * sweep, color))
  local fontSize = math.clamp(math.floor(size * 0.2), style.TYPE.caption, style.TYPE.header)

  table.insert(
    layers,
    ui.row({ key = "number", width = size, height = size, align = "center", justify = "center" }, {
      M.number(item.value, model.unit, model.decimals, "on_surface", fontSize, box.tween, `gauge{index}`),
    })
  )

  if hasLimits and isArc and size >= LIMITS_MIN then
    limits(layers, model, item, size)
  end

  return stack.new(size, size, layers, "ring")
end

local function gaugeCell(
  model: Model,
  item: ItemModel,
  index: number,
  width: number,
  height: number,
  box: Box,
  isNamed: boolean
): UiNode
  local size = math.min(width, height - (if isNamed then style.text(RING_LABEL) else 0), MAX_RING)
  local children = { dial(model, item, index, size, box, not isNamed) }

  if isNamed then
    table.insert(
      children,
      ui.label({
        key = "name",
        text = itemName(item, index),
        fontSize = style.TYPE.mini,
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

-- A value over its history and a level, as the Monitor plugin draws a resource.
local function levelCell(model: Model, item: ItemModel, index: number, width: number, height: number, box: Box): UiNode
  local color = itemColor(model, item, palette.accent(box.look.palette))
  local isNamed = #(model.items or {}) > 1
  local nameHeight = if isNamed then style.text(RING_LABEL) else 0
  local sparkHeight = height - nameHeight - style.text(HERO_LINE) - BAR_HEIGHT - 2 * style.SPACE.md
  local spark = if box.look.hasSpark and sparkHeight >= MIN_SPARK
    then sparkOf(model, item, width, sparkHeight, box.reveal, color, box.look)
    else nil
  local children: { UiNode } = {}

  if isNamed then
    local name = ui.label({
      text = itemName(item, index),
      fontSize = style.TYPE.dense,
      color = "on_surface_variant",
      maxLines = 1,
      maxWidth = width,
    })
    table.insert(children, ui.row({ key = "name", height = nameHeight, align = "center" }, { name }))
  end

  local normal = itemColor(model, item, "on_surface")
  table.insert(
    children,
    ui.row({ key = "value", height = style.text(HERO_LINE), align = "center" }, {
      M.number(item.value, model.unit, model.decimals, normal, style.TYPE.header, box.tween, `gauge{index}`),
    })
  )

  if spark then
    table.insert(
      children,
      ui.row({ key = "history", height = sparkHeight + style.SPACE.md, align = "start" }, { spark })
    )
  end

  table.insert(
    children,
    meter.level(box.look.meter, {
      share = box.tween(`level{index}`, share(item), motion.SLOW_EFFECT),
      color = color,
      width = width,
      height = BAR_HEIGHT,
      limit = if box.look.hasThresholds then limitOf(model, item) else nil,
    })
  )

  return ui.column({
    key = `cell{index}`,
    width = width,
    height = height,
    gap = if spark then 0 else style.SPACE.sm,
    align = "start",
    justify = if spark then "start" else "center",
  }, children)
end

function M.gauge(model: Model, box: Box): UiNode
  local items = model.items or {}
  local isNamed = #items > 1
  local size = if #items > 3 then RING_MIN + style.text(RING_LABEL) else math.min(box.height, 110)

  if box.look.gauge == "level" then
    return grid(#items, box, style.text(TILE_WIDTH), style.text(TILE_HEIGHT), function(index, width, height)
      return levelCell(model, items[index], index, width, height, box)
    end)
  end

  return grid(#items, box, size, size, function(index, width, height)
    return gaugeCell(model, items[index], index, width, height, box, isNamed)
  end)
end

local function percentOf(value: number?, total: number): string
  return units.format((value or 0) / total * 100, { unit = "percent", decimals = 1, separator = units.separator() })
end

-- The host rounds both ends of an arc, so slices drawn side by side turn into loose pills. Each one
-- starts under the slice before it, which is drawn over it: only one end of each shows, and every
-- joint has the same shape. Arcs stop half a thickness early, which is where a round end adds.
local function donutThickness(size: number): number
  return math.clamp(math.floor(size * DONUT_THICKNESS_RATIO), 8, MAX_DONUT_THICKNESS)
end

local function sliceColor(model: Model, items: { ItemModel }, i: number, box: Box): string
  local color = palette.series(i, items[i].color, model.colors, box.look.palette)
  local picked = box.state.hint or box.state.focus

  -- The slices overlap, so a faded one must stay opaque.
  return if picked == nil or picked == i then color else palette.mix(color, palette.surface(), FADED)
end

-- Where each slice ends, from 0 to 1, starting with the largest: its end is the one that shows
-- rounded, and a sliver there would be lost under it.
local function sliceEnds(items: { ItemModel }, total: number): { { index: number, to: number } }
  local largest = 1

  for i, item in items do
    if (item.value or 0) > (items[largest].value or 0) then
      largest = i
    end
  end

  local ends: { { index: number, to: number } } = {}
  local reached = 0

  for offset = 0, #items - 1 do
    local index = (largest - 1 + offset) % #items + 1
    local part = math.max(0, items[index].value or 0) / total

    if part > 0 then
      reached += math.max(part, MIN_ARC)
      table.insert(ends, { index = index, to = reached })
    end
  end

  for _, slice in ends do
    slice.to /= reached
  end

  return ends
end

local function slices(layers: { UiNode }, model: Model, items: { ItemModel }, total: number, size: number, box: Box)
  local thickness = donutThickness(size)
  local cap = thickness / 2 / (math.pi * (size - thickness))
  local ends = sliceEnds(items, total)

  for i = #ends, 1, -1 do
    local slice = ends[i]
    -- The first slice shows both ends, the second lying on the last slice.
    local from = if i == 1 then cap else math.max(cap, ends[i - 1].to - UNDERLAP * cap)
    local to = if i == #ends then 1 + UNDERLAP * cap else math.max(from + MIN_ARC, slice.to - cap)
    local progress = math.clamp(to * box.reveal - from, 0, 1)

    if progress > 0 then
      table.insert(
        layers,
        ui.ring({
          key = `slice{slice.index}`,
          width = size,
          height = size,
          thickness = thickness,
          progress = if #ends == 1 then box.reveal else progress,
          rotation = from * 360,
          fill = sliceColor(model, items, slice.index, box),
          track = "on_surface/0",
        })
      )
    end
  end
end

local function donut(model: Model, items: { ItemModel }, total: number, size: number, box: Box): UiNode
  local layers: { UiNode } = {}

  if total > 0 then
    slices(layers, model, items, total, size, box)
  else
    local thickness = donutThickness(size)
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

  local picked = items[box.state.hint or box.state.focus or 0]
  local children = {
    ui.label({
      key = "total",
      text = text.value(if picked then picked.value else total, model.unit, model.decimals),
      fontSize = math.clamp(size * 0.14, style.TYPE.caption, style.TYPE.header),
      fontWeight = "bold",
    }),
  }

  if picked and total > 0 then
    table.insert(
      children,
      ui.label({
        key = "percent",
        text = percentOf(picked.value, total),
        fontSize = style.TYPE.mini,
        color = "on_surface_variant",
      })
    )
  end

  table.insert(
    layers,
    ui.column({ key = "middle", width = size, height = size, align = "center", justify = "center", gap = 0 }, children)
  )

  return stack.new(size, size, layers, "donut")
end

-- The same shares in one straight bar.
local function shareBar(model: Model, items: { ItemModel }, total: number, width: number, box: Box): UiNode
  local parts: { UiNode } = {}
  local count = 0

  for _, item in items do
    count += if (item.value or 0) > 0 then 1 else 0
  end

  local room = width - math.max(0, count - 1) * SHARE_BAR_GAP

  for i, item in items do
    local value = math.max(0, item.value or 0)

    if value > 0 then
      table.insert(
        parts,
        ui.box({
          key = `part{i}`,
          width = math.max(1, value / total * room * box.reveal),
          height = SHARE_BAR_HEIGHT,
          radius = style.radius(style.RADIUS.sm),
          fill = sliceColor(model, items, i, box),
        })
      )
    end
  end

  return ui.row({ key = "shares", width = width, height = SHARE_BAR_HEIGHT, gap = SHARE_BAR_GAP }, parts)
end

local function hinting(box: Box, index: number): ((string, string) -> ())?
  local events = box.events

  if events == nil then
    return nil
  end

  return function(isIn)
    if isIn == "true" then
      events.onHint(index)
    elseif box.state.hint == index then
      events.onHint(nil)
    end
  end
end

-- Is the slice the one pointed at in the list, or kept by a click?
local function isPickedSlice(box: Box, index: number): boolean
  return (box.state.hint or box.state.focus) == index
end

local function sliceParts(
  model: Model,
  item: ItemModel,
  index: number,
  total: number,
  width: number,
  box: Box
): { UiNode }
  local isPicked = isPickedSlice(box, index)
  local color = palette.series(index, item.color, model.colors, box.look.palette)

  local children = {
    ui.box({
      width = style.SPACE.sm,
      height = style.SPACE.sm,
      radius = style.radius(style.RADIUS.sm),
      fill = color,
    }),
    ui.label({
      text = itemName(item, index),
      fontSize = style.TYPE.caption,
      color = if isPicked then "on_surface" else "on_surface_variant",
      flexGrow = 1,
      maxLines = 1,
    }),
  }

  if width >= style.text(SLICE_VALUE_WIDTH) then
    table.insert(
      children,
      ui.label({
        text = text.value(item.value, model.unit, model.decimals),
        fontSize = style.TYPE.caption,
        fontWeight = "semibold",
      })
    )
  end

  table.insert(
    children,
    cell.new("percent", style.text(PERCENT_WIDTH), "end", {
      text = percentOf(item.value, total),
      fontSize = style.TYPE.mini,
      color = "on_surface_variant",
    })
  )

  return children
end

local function sliceRow(
  model: Model,
  items: { ItemModel },
  index: number,
  total: number,
  width: number,
  box: Box
): UiNode
  local events = box.events
  local isPicked = isPickedSlice(box, index)

  return ui.row({
    key = `slice{index}`,
    width = width,
    height = style.text(SLICE_ROW),
    gap = style.SPACE.sm,
    align = "center",
    paddingH = style.SPACE.sm,
    radius = style.radius(style.RADIUS.md),
    fill = if isPicked then "on_surface/0.06" else "on_surface/0",
    onClick = if events
      then function()
        events.onFocus(index)
      end
      else nil,
    onHover = hinting(box, index),
  }, sliceParts(model, items[index], index, total, width, box))
end

local function sliceRows(
  model: Model,
  items: { ItemModel },
  total: number,
  width: number,
  height: number,
  box: Box
): UiNode
  local fits = math.max(1, height // style.text(SLICE_ROW))
  local shown = if #items > fits then fits - 1 else #items
  local rows: { UiNode } = {}

  for i = 1, math.max(1, shown) do
    table.insert(rows, sliceRow(model, items, i, math.max(total, 1e-9), width, box))
  end

  if #items > shown then
    table.insert(rows, moreLabel(#items - #rows, "card.more"))
  end

  return ui.column({ key = "slices", width = width, gap = 0 }, rows)
end

function M.pie(model: Model, box: Box): UiNode
  local items = model.items or {}
  local inner = box.width - 2 * box.padding
  local total = 0

  for _, item in items do
    total += math.max(0, item.value or 0)
  end

  if box.look.pie == "bar" and total > 0 then
    local rows = sliceRows(model, items, total, inner, box.height - SHARE_BAR_HEIGHT - GAP, box)
    return ui.column(
      { key = "pie", width = box.width, height = box.height, paddingH = box.padding, gap = GAP, align = "start" },
      { shareBar(model, items, total, inner, box), rows }
    )
  end

  -- In a narrow card the names matter more than a large donut.
  local spare = math.max(RING_MIN, inner - style.text(MIN_LIST) - style.SPACE.md)
  local size = math.min(box.height, inner * DONUT_SHARE, MAX_DONUT, spare)
  local listWidth = math.min(MAX_SLICE_ROW, inner - size - style.SPACE.md)

  return ui.row({
    key = "pie",
    width = box.width,
    height = box.height,
    paddingH = box.padding,
    gap = style.SPACE.md,
    align = "center",
    justify = if box.width > size + listWidth + 3 * box.padding then "center" else "start",
  }, {
    donut(model, items, total, size, box),
    sliceRows(model, items, total, listWidth, box.height, box),
  })
end

local function bar(model: Model, item: ItemModel, index: number, width: number, box: Box): UiNode
  local accent = palette.accent(box.look.palette)
  local color = itemColor(model, item, accent)
  local limit = if box.look.hasThresholds then limitOf(model, item) else nil

  return ui.column(
    { key = `bar{index}`, width = width, height = style.text(ROW_HEIGHT), gap = style.SPACE.xs, justify = "center" },
    {
      ui.row({ gap = GAP, align = "center" }, {
        ui.label({
          text = itemName(item, index),
          fontSize = style.TYPE.caption,
          fontWeight = "medium",
          flexGrow = 1,
          maxLines = 1,
        }),
        ui.label({
          text = text.value(item.value, model.unit, model.decimals),
          fontSize = style.TYPE.caption,
          fontWeight = "semibold",
          color = if color == accent then "on_surface" else color,
        }),
      }),
      meter.level(box.look.meter, {
        share = box.tween(`bar{index}`, share(item), motion.SLOW_EFFECT),
        color = color,
        width = width,
        height = BAR_HEIGHT,
        limit = limit,
      }),
    }
  )
end

function M.bars(model: Model, box: Box): UiNode
  local items = model.items or {}
  local width = box.width - 2 * box.padding
  local fits = math.max(1, box.height // style.text(ROW_HEIGHT))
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
    gap = math.clamp((box.height - #rows * style.text(ROW_HEIGHT)) / math.max(1, #rows - 1), 0, MAX_BAR_GAP),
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

    widths[c] = math.clamp(longest, MIN_COLUMN, MAX_COLUMN) * style.text(CHARACTER) + GAP
    sum += widths[c]
  end

  for c, width in widths do
    widths[c] = width * total / sum
  end

  return widths
end

local function headCell(source: types.TableModel, c: number, width: number, box: Box): UiNode
  local sort, events = box.state.sort, box.events
  local isSorted = sort ~= nil and sort.column == c
  local arrow = if sort and isSorted then (if sort.isDescending then " ↓" else " ↑") else ""

  return ui.row({
    key = `cell{c}`,
    width = width,
    height = style.text(TABLE_HEAD),
    align = "center",
    justify = if source.numeric[c] then "end" else "start",
    radius = style.radius(style.RADIUS.sm),
    fill = if events and box.state.hint == c then "on_surface/0.08" else nil,
    onHover = hinting(box, c),
    onClick = if events
      then function()
        events.onSort(c)
      end
      else nil,
  }, {
    ui.label({
      text = `{source.columns[c]}{arrow}`,
      fontSize = style.TYPE.mini,
      fontWeight = if isSorted then "semibold" else "normal",
      color = if isSorted then "on_surface" else "on_surface_variant",
      maxWidth = width,
      maxLines = 1,
    }),
  })
end

local function tableRow(source: types.TableModel, row: TableRow, widths: { number }, box: Box): UiNode
  local labels: { UiNode } = {}

  for c, value in row.cells do
    local isNumber = source.numeric[c]

    if row.isHead then
      table.insert(labels, headCell(source, c, widths[c] - GAP, box))
      continue
    end

    table.insert(
      labels,
      cell.new(`cell{c}`, widths[c] - GAP, if isNumber then "end" else "start", {
        text = value,
        fontSize = style.TYPE.caption,
        fontWeight = if isNumber then "semibold" else "normal",
        color = if row.colors then row.colors[c] or "on_surface" else "on_surface",
      })
    )
  end

  return ui.row({ key = row.key, height = row.height, gap = GAP, align = "center" }, labels)
end

local function rowColors(model: Model, row: number): { [number]: string? }
  local colors = if model.table and model.table.colors then model.table.colors[row] else nil
  local result: { [number]: string? } = {}

  for c, name in colors or {} do
    result[c] = if name == "" then "on_surface" else palette.threshold(name, model.colors, "on_surface")
  end

  return result
end

function M.table(model: Model, box: Box): UiNode
  local source: types.TableModel = model.table or { columns = {}, numeric = {}, rows = {}, total = 0 }
  local widths = columnWidths(source, box.width - 2 * box.padding + GAP)
  local hasHead = table.concat(source.columns) ~= ""
  local room = box.height - (if hasHead then style.text(TABLE_HEAD) else 0)
  local fits = math.max(1, room // (style.text(TABLE_ROW) + 1))
  local shown = math.min(#source.rows, if source.total > fits then math.max(1, fits - 1) else source.total)
  local lines = if source.total > shown then shown + 1 else shown
  -- The rows share what is left over, so a cut table ends where its card does.
  local height = math.clamp(room // math.max(1, lines) - 1, style.text(TABLE_ROW), style.text(MAX_TABLE_ROW))
  local rows: { UiNode } = {}

  if hasHead then
    local head: TableRow = { key = "head", cells = source.columns, height = style.text(TABLE_HEAD), isHead = true }
    table.insert(rows, tableRow(source, head, widths, box))
  end

  for i, r in tables.order(source, box.state.sort) do
    if i > shown then
      break
    end

    if #rows > 0 then
      table.insert(rows, ui.separator({ key = `rule{i}` }))
    end

    local row: TableRow =
      { key = `row{i}`, cells = source.rows[r], height = height, isHead = false, colors = rowColors(model, r) }
    table.insert(rows, tableRow(source, row, widths, box))
  end

  local rest = math.min(height, room - shown * (height + 1))

  if source.total > shown and rest >= style.text(REST_HEIGHT) then
    table.insert(
      rows,
      ui.row({ key = "rest", height = rest, align = "center" }, { moreLabel(source.total - shown, "card.more_rows") })
    )
  end

  return ui.column({ key = "table", width = box.width, height = box.height, paddingH = box.padding, gap = 0 }, rows)
end

return table.freeze(M)
