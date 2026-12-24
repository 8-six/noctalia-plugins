--!strict
-- Turns parsed frames into the model a card draws. Colors stay as Grafana names: the entry that
-- draws picks the theme color, so a theme change needs no new query.

local card = require("./card.luau")
local frames = require("./frames.luau")
local types = require("./types.luau")
local units = require("./units.luau")
local util = require("./util.luau")

type Spec = types.Spec
type Model = types.Model
type SeriesModel = types.SeriesModel
type ItemModel = types.ItemModel

export type Options = { buckets: number, separator: string }

local VERSION = 2 -- bump when the shape changes: an older cached model is discarded
local MAX_SERIES, MAX_ITEMS = 24, 24
local MAX_COLUMNS, MAX_ROWS = 8, 50
local GAUGE_HEADROOM = 1.25
local PERCENT_TOP: { [string]: number } = { percent = 100, percentunit = 1 }
local ITEM_KINDS: { [string]: boolean } = { stat = true, gauge = true, bargauge = true }

local M = { VERSION = VERSION }

local function buildSeries(
  spec: Spec,
  parsed: frames.Parsed,
  fromMs: number,
  toMs: number,
  buckets: number
): { SeriesModel }
  local list: { SeriesModel } = {}

  for i = 1, math.min(#parsed.series, MAX_SERIES) do
    local series = parsed.series[i]
    local override: types.FieldOverride = spec.overrides[series.name] or {}
    local summary = frames.summarize(series.values)
    table.insert(list, {
      name = override.displayName or series.name,
      color = override.color,
      unit = override.unit or spec.unit or series.unit,
      segments = frames.resample(series, fromMs, toMs, buckets),
      first = if summary then summary.first else nil,
      last = if summary then summary.last else nil,
      min = if summary then summary.min else nil,
      max = if summary then summary.max else nil,
      reduced = frames.reduce(series.values, spec.reduceCalc),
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

-- The panel's limits; else 0-100 for percentages; else room above the value and the last threshold.
function M.gaugeRange(spec: Spec, value: number?): (number, number)
  local low = spec.min or 0

  local fixed: number? = spec.max or PERCENT_TOP[spec.unit or ""]

  if fixed then
    return low, fixed
  end

  local steps: { types.Step } = spec.thresholds or {}
  local last: types.Step? = steps[#steps]
  local top: number = if last then last.value or 0 else 0

  return low, math.max(top * GAUGE_HEADROOM, (value or 0) * GAUGE_HEADROOM, low + 1)
end

-- A table as items: its first text column names the first numeric one.
local function itemsFromTable(source: frames.Table): { ItemModel }
  local valueColumn = table.find(source.numeric, true)
  local nameColumn = table.find(source.numeric, false)
  local items: { ItemModel } = {}

  if valueColumn == nil then
    return items
  end

  for r = 1, math.min(#source.raw, MAX_ITEMS) do
    local name = if nameColumn then source.rows[r][nameColumn] else source.columns[valueColumn]
    table.insert(items, { name = name, value = tonumber(source.raw[r][valueColumn]) })
  end

  return items
end

local function buildItems(spec: Spec, series: { SeriesModel }, tables: { frames.Table }): { ItemModel }
  local items: { ItemModel } = {}

  for _, entry in series do
    table.insert(items, {
      name = entry.name,
      value = entry.reduced,
      color = entry.color,
      segments = entry.segments,
      first = entry.first,
    })
  end

  if #items == 0 and tables[1] then
    items = itemsFromTable(tables[1])
  end

  if spec.type ~= "stat" then
    for _, item in items do
      item.lo, item.hi = M.gaugeRange(spec, item.value)
    end
  end

  return items
end

-- Series shown as a table: name and last value.
local function tableFromSeries(series: { SeriesModel }): frames.Table?
  if #series == 0 then
    return nil
  end

  local result: frames.Table = { columns = { "", "" }, numeric = { false, true }, rows = {}, raw = {} }

  for i, entry in series do
    result.rows[i] = { entry.name, "" }
    result.raw[i] = { entry.name, entry.last }
  end

  return result
end

local function buildTable(spec: Spec, source: frames.Table?, separator: string): types.TableModel?
  if source == nil then
    return nil
  end

  local columns = math.min(#source.columns, MAX_COLUMNS)
  local options: units.Options = { unit = spec.unit or "none", decimals = spec.decimals, separator = separator }
  local rows = table.create(math.min(#source.raw, MAX_ROWS)) :: { { string } }

  for r = 1, math.min(#source.raw, MAX_ROWS) do
    local row = table.create(columns) :: { string }

    for c = 1, columns do
      local value = source.raw[r][c]
      row[c] = if source.numeric[c] and type(value) == "number" then units.format(value, options) else source.rows[r][c]
    end

    rows[r] = row
  end

  return {
    columns = table.move(source.columns, 1, columns, 1, {}),
    numeric = table.move(source.numeric, 1, columns, 1, {}),
    rows = rows,
    total = #source.raw,
  }
end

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

-- What the panel type itself asks for: a scale, items or a table.
local function fill(model: Model, spec: Spec, series: { SeriesModel }, tables: { frames.Table }, separator: string)
  if model.kind == "timeseries" then
    local low, high = valueBounds(series)
    model.series = series
    model.yMin, model.yMax = spec.min or low, spec.max or high
    model.yFixedMin, model.yFixedMax = spec.min ~= nil, spec.max ~= nil
  elseif ITEM_KINDS[model.kind] then
    model.items = buildItems(spec, series, tables)
  elseif model.kind == "table" then
    model.table = buildTable(spec, tables[1] or tableFromSeries(series), separator)
  end
end

function M.build(
  effective: card.Effective,
  parsed: frames.Parsed,
  fromMs: number,
  toMs: number,
  options: Options
): Model
  local spec = effective.spec
  local model = empty(effective, fromMs, toMs, options.buckets)
  model.errors = parsed.errors
  model.notices = parsed.notices

  if spec.transformations > 0 then
    table.insert(model.notices, "transformations")
  end

  local series = buildSeries(spec, parsed, fromMs, toMs, options.buckets)

  if #parsed.series > MAX_SERIES then
    model.hiddenSeries = #parsed.series - MAX_SERIES
  end

  if model.unit == nil and series[1] then
    model.unit = series[1].unit
  end

  if model.kind == "timeseries" and #series == 0 and parsed.tables[1] then
    model.kind = "table"
  end

  fill(model, spec, series, parsed.tables, options.separator)

  return model
end

function M.hasData(model: Model): boolean
  return (model.series ~= nil and #model.series > 0) or (model.items ~= nil and #model.items > 0) or model.table ~= nil
end

-- Can this version draw a model read from the disk cache?
function M.isCurrent(value: any): boolean
  return util.asTable(value).version == VERSION
end

return table.freeze(M)
