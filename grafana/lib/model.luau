--!strict
-- Turns parsed frames into the model a card draws. Colors stay as Grafana names: the entry that
-- draws picks the theme color, so a theme change needs no new query.

local card = require("./card.luau")
local columns = require("./columns.luau")
local frames = require("./frames.luau")
local items = require("./items.luau")
local tables = require("./tables.luau")
local transform = require("./transform.luau")
local turns = require("../shared/turns.luau")
local types = require("./types.luau")
local util = require("./util.luau")

type Spec = types.Spec
type Model = types.Model
type ItemModel = types.ItemModel
type SeriesModel = types.SeriesModel

export type Options = { buckets: number, separator: string }

type Sources = { series: { SeriesModel }, parsed: frames.Parsed, table: frames.LazyTable? }

local VERSION = 6 -- bump when the shape changes: an older cached model is discarded
local MAX_SERIES = 24
local MAX_POINTS = 2400 -- of all the series of a card: every frame of an animation sends them again
local MAX_LINES = 96 -- the same: a series is a line, and one more after each hole
local ITEM_KINDS: { [string]: boolean } = { stat = true, gauge = true, bargauge = true, piechart = true }

local M = { VERSION = VERSION }

local function empty(effective: card.Effective, fromMs: number, toMs: number, buckets: number): Model
  local spec = effective.spec
  return {
    version = VERSION,
    kind = spec.type,
    unit = spec.unit,
    decimals = spec.decimals,
    thresholds = spec.thresholds,
    colors = effective.colors,
    fromMs = fromMs,
    toMs = toMs,
    buckets = buckets,
    errors = {},
    notices = {},
  }
end

function M.text(effective: card.Effective, nowMs: number): Model
  local model = empty(effective, nowMs, nowMs, 1)
  model.content = effective.spec.content or ""

  return model
end

local function buildSeries(
  spec: Spec,
  parsed: frames.Parsed,
  fromMs: number,
  toMs: number,
  buckets: number
): { SeriesModel }
  local list: { SeriesModel } = {}
  local shown = math.min(#parsed.series, MAX_SERIES)

  for i = 1, shown do
    local series = parsed.series[i]
    turns.breathe()
    local override: types.FieldOverride = spec.overrides[series.name] or {}
    local summary = frames.summarize(series.values, #series.times)
    table.insert(list, {
      name = override.displayName or series.name,
      color = override.color,
      unit = override.unit or spec.unit or series.unit,
      segments = frames.resample(series, fromMs, toMs, buckets, MAX_LINES // shown),
      first = if summary then summary.first else nil,
      last = if summary then summary.last else nil,
      min = if summary then summary.min else nil,
      max = if summary then summary.max else nil,
      reduced = frames.reduce(series.values, #series.times, spec.reduceCalc),
    })
  end

  return list
end

local function valueBounds(series: { SeriesModel }): (number, number)
  local low, high = math.huge, -math.huge

  for _, entry in series do
    local entryLow, entryHigh = entry.min, entry.max

    if entryLow and entryHigh then
      low, high = math.min(low, entryLow), math.max(high, entryHigh)
    end
  end

  if low > high then
    return 0, 1
  end

  return low, high
end

local function fillTimeseries(model: Model, spec: Spec, series: { SeriesModel })
  local low, high = valueBounds(series)
  model.series = series
  model.yMin, model.yMax = spec.min or low, spec.max or high
  model.yFixedMin, model.yFixedMax = spec.min ~= nil, spec.max ~= nil
end

local function fillColumns(model: Model, spec: Spec, sources: Sources)
  local source = sources.table
  local built = if #sources.parsed.series > 0
    then columns.fromSeries(spec, sources.parsed.series)
    elseif source then columns.fromTable(spec, source())
    else nil

  if built == nil then
    return
  end

  local low, high = columns.measure(built)
  model.columns = built
  model.yMin, model.yMax = spec.min or low, spec.max or high
  model.yFixedMin, model.yFixedMax = true, spec.max ~= nil
end

-- What the panel type itself asks for: a scale, columns, items or a table.
local function fill(model: Model, spec: Spec, sources: Sources, separator: string)
  if model.kind == "timeseries" then
    fillTimeseries(model, spec, sources.series)
  elseif model.kind == "barchart" then
    fillColumns(model, spec, sources)
  elseif ITEM_KINDS[model.kind] then
    local source = if #sources.series == 0 and sources.table then sources.table() else nil
    model.items = items.build(spec, sources.series, source)
  elseif model.kind == "table" then
    local isOneFrame = #sources.parsed.tables == 1
    local joined = if isOneFrame then nil else tables.fromSeries(sources.series)
    local source = joined or (if sources.table then sources.table() else nil)
    model.table = if source then tables.build(spec, source, separator) else nil
  end
end

-- Transformations work on tables. A result that still has times goes back to being series.
local function transformed(spec: Spec, parsed: frames.Parsed): frames.Parsed
  local source = parsed.tables[1]

  if spec.transforms == nil or source == nil then
    return parsed
  end

  local result = transform.apply(source(), spec.transforms)

  return {
    series = frames.seriesFromTable(result),
    tables = {
      function()
        return result
      end,
    },
    errors = parsed.errors,
    notices = parsed.notices,
  }
end

function M.build(
  effective: card.Effective,
  answer: frames.Parsed,
  fromMs: number,
  toMs: number,
  options: Options
): Model
  local spec = effective.spec
  local parsed = transformed(spec, answer)
  local shown = math.clamp(#parsed.series, 1, MAX_SERIES)
  local buckets = math.min(options.buckets, MAX_POINTS // shown)
  local model = empty(effective, fromMs, toMs, buckets)
  model.errors, model.notices = parsed.errors, parsed.notices

  if spec.transformations > 0 then
    table.insert(model.notices, "transformations")
  end

  local series = buildSeries(spec, parsed, fromMs, toMs, buckets)

  if #parsed.series > MAX_SERIES then
    model.hiddenSeries = #parsed.series - MAX_SERIES
  end

  if model.unit == nil and series[1] then
    model.unit = series[1].unit
  end

  -- A time chart of something without times is still useful as columns.
  if model.kind == "timeseries" and #series == 0 and parsed.tables[1] then
    model.kind = "barchart"
  end

  turns.breathe()
  fill(model, spec, { series = series, parsed = parsed, table = parsed.tables[1] }, options.separator)

  return model
end

local function isFilled(list: { any }?): boolean
  return list ~= nil and #list > 0
end

local function hasValue(list: { ItemModel }?): boolean
  for _, item in list or {} do
    if item.value ~= nil then
      return true
    end
  end

  return false
end

function M.hasData(model: Model): boolean
  local source = model.table
  local columnsModel = model.columns

  return model.kind == "text"
    or isFilled(model.series)
    or hasValue(model.items)
    or (source ~= nil and #source.rows > 0)
    or (columnsModel ~= nil and #columnsModel.names > 0 and #columnsModel.groups > 0)
end

-- Can this version draw a model read from the disk cache?
function M.isCurrent(value: any): boolean
  return util.asTable(value).version == VERSION
end

return table.freeze(M)
