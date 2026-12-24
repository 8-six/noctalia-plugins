--!strict
-- The text of a table card: units, decimals, names and threshold colors per column.

local frames = require("./frames.luau")
local thresholds = require("./thresholds.luau")
local transform = require("./transform.luau")
local types = require("./types.luau")
local units = require("./units.luau")

type Spec = types.Spec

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

type Column = { index: number, override: types.FieldOverride, options: units.Options }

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

function M.build(spec: Spec, source: frames.Table, separator: string): types.TableModel
  local columns = visibleColumns(spec, source, separator)
  local kept = table.create(#columns) :: { number }
  local names: { [string]: string } = {}

  for i, column in columns do
    kept[i] = column.index
    local displayName = column.override.displayName

    if displayName then
      names[source.columns[column.index]] = displayName
    end
  end

  local picked = transform.pick(source, kept, names)
  local rows, colors: { { string } } = picked.rows, {}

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

  return {
    columns = picked.columns,
    numeric = picked.numeric,
    rows = table.move(rows, 1, math.min(#rows, MAX_ROWS), 1, {}),
    colors = colors,
    total = #source.raw,
  }
end

return table.freeze(M)
