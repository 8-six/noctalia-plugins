--!strict
-- The one value of a card that fits a bar widget or a launcher row.

local palette = require("./palette.luau")
local text = require("./text.luau")
local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")
local units = require("../lib/units.luau")

export type Headline = {
  value: number,
  first: number?, -- at the start of the period
  number: string,
  full: string, -- with the unit
  name: string,
  severity: number,
  color: string,
  progress: number?, -- 0..1, where the value stands in its scale
  segments: { types.Segment }?,
  buckets: number,
}

type Source = {
  name: string,
  value: number?,
  first: number?,
  unit: string?,
  low: number?,
  high: number?,
  segments: { types.Segment }?,
}

local M = {}

function M.count(state: types.CardState?): number
  local model = if state then state.model else nil

  if model == nil then
    return 0
  end

  if model.items and #model.items > 0 then
    return #model.items
  end

  if model.series and #model.series > 0 then
    return #model.series + (model.hiddenSeries or 0)
  end

  return if model.columns then #model.columns.groups else 0
end

local function sourceOf(model: types.Model, index: number): Source?
  local items, series, columns = model.items, model.series, model.columns

  if items and #items > 0 then
    local item = items[math.min(index, #items)]
    return {
      name = item.name,
      value = item.value,
      first = item.first,
      unit = model.unit,
      low = item.lo,
      high = item.hi,
      segments = item.segments,
    }
  end

  if series and #series > 0 then
    local entry = series[math.min(index, #series)]
    return {
      name = entry.name,
      value = entry.last,
      first = entry.first,
      unit = entry.unit or model.unit,
      low = model.yMin,
      high = model.yMax,
      segments = entry.segments,
    }
  end

  if columns and #columns.groups > 0 then
    local group = columns.groups[math.min(index, #columns.groups)]
    return {
      name = group.name,
      value = group.values[#group.values],
      unit = group.unit or model.unit,
      low = model.yMin,
      high = model.yMax,
    }
  end

  return nil
end

function M.of(state: types.CardState?, index: number): Headline?
  local model = if state then state.model else nil
  local source = if model then sourceOf(model, index) else nil

  if model == nil or source == nil or source.value == nil then
    return nil
  end

  local value, low, high = source.value, source.low, source.high
  local options = text.options(source.unit, model.decimals)
  local number = units.split(value, options)
  local severity = thresholds.severity(model.thresholds, value)

  return {
    value = value,
    first = source.first,
    number = number,
    full = units.format(value, options),
    name = text.seriesName(source.name, index),
    severity = severity,
    color = palette.severity(severity, "on_surface"),
    progress = if low and high and high > low then math.clamp((value - low) / (high - low), 0, 1) else nil,
    segments = source.segments,
    buckets = model.buckets,
  }
end

-- The first values of the card, up to `limit`.
function M.list(state: types.CardState?, limit: number): { Headline }
  local list: { Headline } = {}

  for i = 1, math.min(limit, M.count(state)) do
    local value = M.of(state, i)

    if value then
      table.insert(list, value)
    end
  end

  return list
end

-- The value to look at first: the worst one, or the fullest when none is wrong.
function M.worst(values: { Headline }, isScaled: boolean): Headline?
  local found = values[1]

  for _, value in values do
    local isFuller = isScaled and value.severity == found.severity and (value.progress or 0) > (found.progress or 0)

    if value.severity > found.severity or isFuller then
      found = value
    end
  end

  return found
end

return table.freeze(M)
