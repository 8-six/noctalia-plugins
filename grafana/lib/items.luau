--!strict
-- The values of stats, gauges, bars and donuts.

local frames = require("./frames.luau")
local turns = require("../shared/turns.luau")
local types = require("./types.luau")

type Spec = types.Spec
type ItemModel = types.ItemModel

local MAX_ITEMS = 24
local GAUGE_HEADROOM = 1.25
local PERCENT_TOP: { [string]: number? } = { percent = 100, percentunit = 1 }

local M = {}

-- The panel's limits; else 0-100 for percentages; else room above the value and the last threshold.
local function gaugeRange(spec: Spec, value: number?): (number, number)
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

-- One item per row: the first text column names the first number.
local function fromRows(source: frames.Table): { ItemModel }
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

-- One item per numeric column, reduced over its rows, as Grafana does by default.
local function fromColumns(spec: Spec, source: frames.Table): { ItemModel }
  local items: { ItemModel } = {}

  for c, name in source.columns do
    local override: types.FieldOverride = spec.overrides[name] or {}

    if not source.numeric[c] or override.hidden or #items >= MAX_ITEMS then
      continue
    end

    local values = table.create(#source.raw) :: { number? }

    for r, row in source.raw do
      values[r] = tonumber(row[c])
    end

    turns.breathe()

    table.insert(items, {
      name = override.displayName or name,
      color = override.color,
      value = frames.reduce(values, #source.raw, spec.reduceCalc),
    })
  end

  return items
end

local function fromSeries(series: { types.SeriesModel }): { ItemModel }
  local items: { ItemModel } = {}

  for i = 1, math.min(#series, MAX_ITEMS) do
    local entry = series[i]
    table.insert(items, {
      name = entry.name,
      value = entry.reduced,
      color = entry.color,
      segments = entry.segments,
      first = entry.first,
    })
  end

  return items
end

function M.build(spec: Spec, series: { types.SeriesModel }, source: frames.Table?): { ItemModel }
  local items: { ItemModel } = {}

  if #series > 0 then
    items = fromSeries(series)
  elseif source then
    local hasNames = table.find(source.numeric, false) ~= nil or #source.raw > 1
    items = if spec.areRows and hasNames then fromRows(source) else fromColumns(spec, source)
  end

  for _, item in items do
    item.lo, item.hi = gaugeRange(spec, item.value)
  end

  return items
end

return table.freeze(M)
