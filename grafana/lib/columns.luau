--!strict
-- Column charts: categories along the bottom and one or more groups of values, side by side or
-- stacked. The categories come from a table's first text column, or from the times of the series.

local frames = require("./frames.luau")
local turns = require("../shared/turns.luau")
local types = require("./types.luau")

type Spec = types.Spec
type ColumnsModel = types.ColumnsModel
type ColumnGroup = types.ColumnGroup

local MAX_CATEGORIES = 62 -- two months of days
local MAX_GROUPS = 12
local DAY_MS = 86400000
local BREATHE_EVERY = 1024 -- values between two looks at the clock

local M = {}

local function group(spec: Spec, name: string, unit: string?): ColumnGroup
  local override: types.FieldOverride = spec.overrides[name] or {}
  return {
    name = override.displayName or name,
    color = override.color,
    unit = override.unit or spec.unit or unit,
    values = {},
    total = 0,
  }
end

local function categoryColumn(spec: Spec, source: frames.Table): number
  local named = if spec.xField then table.find(source.columns, spec.xField) else nil
  return named or table.find(source.isTime, true) or table.find(source.numeric, false) or 1
end

-- Days computed in UTC would show as the evening before in a local time zone west of it.
local function timeNames(times: { number }): { string }
  local names = table.create(#times) :: { string }
  local areDays, areUtcDays = true, true

  for i, time in times do
    areUtcDays = areUtcDays and time % DAY_MS == 0
    areDays = areDays and (i == 1 or time - times[i - 1] >= DAY_MS * 0.9)
  end

  for i, time in times do
    if areUtcDays then
      names[i] = os.date("!%d/%m", time // 1000) :: any
    else
      names[i] = noctalia.formatTime(if areDays then "%d/%m" else "%H:%M", time // 1000)
    end
  end

  return names
end

local function categoryNames(source: frames.Table, category: number, first: number): { string }
  local names: { string }, times: { number } = {}, {}

  for r = first, #source.rows do
    table.insert(names, source.rows[r][category])
    table.insert(times, tonumber(source.raw[r][category]) or 0)
  end

  return if source.isTime[category] then timeNames(times) else names
end

function M.fromTable(spec: Spec, source: frames.Table): ColumnsModel
  local category = categoryColumn(spec, source)
  local first = math.max(1, #source.rows - MAX_CATEGORIES + 1)
  local groups: { ColumnGroup } = {}

  for c, name in source.columns do
    local override: types.FieldOverride = spec.overrides[name] or {}

    if c == category or not source.numeric[c] or override.hidden or #groups >= MAX_GROUPS then
      continue
    end

    local entry = group(spec, name, nil)

    for r = first, #source.raw do
      table.insert(entry.values, tonumber(source.raw[r][c]) or 0)
    end

    table.insert(groups, entry)
  end

  return { names = categoryNames(source, category, first), groups = groups, isStacked = spec.isStacked == true }
end

-- The last times of all the series, in order.
local function lastTimes(series: { frames.Series }): { number }
  local seen: { [number]: boolean } = {}
  local times: { number } = {}

  for _, entry in series do
    for i, time in entry.times do
      if not seen[time] then
        seen[time] = true
        table.insert(times, time)
      end

      if i % BREATHE_EVERY == 0 then
        turns.breathe()
      end
    end
  end

  if #times > MAX_CATEGORIES then
    local first = frames.nth(times, #times - MAX_CATEGORIES + 1)
    local last: { number } = {}

    for i, time in times do
      if time >= first then
        table.insert(last, time)
      end

      if i % BREATHE_EVERY == 0 then
        turns.breathe()
      end
    end

    times = last
  end

  table.sort(times)

  return times
end

function M.fromSeries(spec: Spec, series: { frames.Series }): ColumnsModel
  local times = lastTimes(series)

  local groups: { ColumnGroup } = {}

  for i = 1, math.min(#series, MAX_GROUPS) do
    local source = series[i]
    local entry = group(spec, source.name, source.unit)
    local byTime: { [number]: number? } = {}

    for j, time in source.times do
      byTime[time] = source.values[j]

      if j % BREATHE_EVERY == 0 then
        turns.breathe()
      end
    end

    for j, time in times do
      entry.values[j] = byTime[time] or 0
    end

    table.insert(groups, entry)
  end

  return { names = timeNames(times), groups = groups, isStacked = spec.isStacked == true }
end

-- Fills each group's total and returns the limits of the axis; columns always start at zero.
function M.measure(model: ColumnsModel): (number, number)
  local low, high = 0, 0

  for i in model.names do
    local up, down = 0, 0

    for _, entry in model.groups do
      local value = entry.values[i]
      entry.total += value

      if model.isStacked then
        up += math.max(0, value)
        down += math.min(0, value)
      else
        up, down = math.max(up, value), math.min(down, value)
      end
    end

    low, high = math.min(low, down), math.max(high, up)
  end

  return low, high
end

return table.freeze(M)
