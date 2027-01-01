--!strict
-- The text of a table card: units, decimals, names and threshold colors per column.

local frames = require("./frames.luau")
local interaction = require("./interaction.luau")
local thresholds = require("./thresholds.luau")
local transform = require("./transform.luau")
local types = require("./types.luau")
local units = require("./units.luau")

type Spec = types.Spec

type Column = { index: number, override: types.FieldOverride, options: units.Options }

local MAX_COLUMNS, MAX_ROWS = 8, 50

local M = {}

-- Series shown as a table: name and last value.
function M.fromSeries(series: { types.SeriesModel }): frames.Table?
  if #series == 0 then
    return nil
  end

  local result: frames.Table =
    { columns = { "", "" }, numeric = { false, true }, isTime = { false, false }, rows = {}, raw = {} }

  for i, entry in series do
    result.rows[i] = { entry.name, "" }
    result.raw[i] = { entry.name, entry.last }
  end

  return result
end

-- The rows in the order to show them, as indexes into `rows`.
function M.order(source: types.TableModel, sort: interaction.Sort?): { number }
  local order = table.create(#source.rows) :: { number }
  local ranks = if sort and source.ranks then source.ranks[sort.column] else nil

  for r in source.rows do
    order[r] = r
  end

  if sort and ranks then
    table.sort(order, function(a: number, b: number)
      return if sort.isDescending then ranks[a] > ranks[b] else ranks[a] < ranks[b]
    end)
  end

  return order
end

local function visibleColumns(spec: Spec, source: frames.Table, separator: string): { Column }
  local columns: { Column } = {}

  for c, name in source.columns do
    local override: types.FieldOverride = spec.overrides[name] or {}

    if override.hidden or #columns >= MAX_COLUMNS then
      continue
    end

    local options: units.Options = {
      unit = override.unit or spec.unit or "none",
      decimals = override.decimals or spec.decimals,
      separator = separator,
    }
    table.insert(columns, { index = c, override = override, options = options })
  end

  return columns
end

local function cellColor(spec: Spec, column: Column, value: number): string?
  if not (column.override.isColored or spec.isColored) then
    return nil
  end

  local step = thresholds.active(column.override.thresholds or spec.thresholds, value)

  return if step then step.color else nil
end

-- The place of each kept row when the column is in ascending order. The cells reach the panel as text
-- with units, which no longer sorts, so the order is worked out here.
local function ranksOf(source: frames.Table, c: number): { number }
  local count = math.min(#source.rows, MAX_ROWS)
  local order = table.create(count) :: { number }
  local isNumeric = source.numeric[c] or source.isTime[c]

  for r = 1, count do
    order[r] = r
  end

  local function key(r: number): any
    return if isNumeric then tonumber(source.raw[r][c]) or -math.huge else string.lower(source.rows[r][c] or "")
  end

  table.sort(order, function(a: number, b: number)
    local first, second = key(a), key(b)
    return if first == second then a < b else first < second
  end)

  local ranks = table.create(count, 0) :: { number }

  for place, r in order do
    ranks[r] = place
  end

  return ranks
end

function M.build(spec: Spec, source: frames.Table, separator: string): types.TableModel
  local columns = visibleColumns(spec, source, separator)
  local kept = table.create(#columns) :: { number }
  local names: { [string]: string? } = {}

  for i, column in columns do
    kept[i] = column.index
    local displayName = column.override.displayName

    if displayName then
      names[source.columns[column.index]] = displayName
    end
  end

  local picked = transform.pick(source, kept, names)
  local rows, colors: { { string } } = picked.rows, {}
  local ranks: { { number } } = {}

  for r = 1, math.min(#rows, MAX_ROWS) do
    -- No holes: the state that carries this to the panels keeps only complete lists.
    local rowColors = table.create(#columns, "") :: { string }

    for c, column in columns do
      local value = picked.raw[r][c]

      if not picked.numeric[c] or type(value) ~= "number" then
        continue
      end

      rows[r][c] = units.format(value, column.options)
      local color = cellColor(spec, column, value)

      if color then
        rowColors[c] = color
      end
    end

    colors[r] = rowColors
  end

  for c in columns do
    ranks[c] = ranksOf(picked, c)
  end

  return {
    columns = picked.columns,
    numeric = picked.numeric,
    ranks = ranks,
    rows = table.move(rows, 1, math.min(#rows, MAX_ROWS), 1, {}),
    colors = colors,
    total = source.total or #source.raw,
  }
end

return table.freeze(M)
