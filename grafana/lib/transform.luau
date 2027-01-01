--!strict
-- The Grafana transformations a card can redo by itself, applied to tables.

local frames = require("./frames.luau")
local turns = require("../shared/turns.luau")
local types = require("./types.luau")
local util = require("./util.luau")

type Table = frames.Table
type Transform = types.Transform

local BREATHE_ROWS = 64 -- between two looks at the clock

local M = {}

function M.pick(source: Table, kept: { number }, names: { [string]: string? }): Table
  local result: Table = { columns = {}, numeric = {}, isTime = {}, rows = {}, raw = {}, total = source.total }

  for i, c in kept do
    local name = source.columns[c]
    result.columns[i] = names[name] or name
    result.numeric[i], result.isTime[i] = source.numeric[c], source.isTime[c]
  end

  for r, cells in source.rows do
    local row: { string }, raw: { any } = {}, {}

    for i, c in kept do
      row[i], raw[i] = cells[c], source.raw[r][c]
    end

    result.rows[r], result.raw[r] = row, raw

    if r % BREATHE_ROWS == 0 then
      turns.breathe()
    end
  end

  return result
end

local function columnIndex(source: Table, name: any): number?
  return table.find(source.columns, name)
end

-- Long rows (day, status, amount) to one column per status. Rows and columns keep the order in
-- which the query returns them.
local function toMatrix(source: Table, options: any): Table
  local rowAt = columnIndex(source, options.rowField)
  local columnAt = columnIndex(source, options.columnField)
  local valueAt = columnIndex(source, options.valueField)

  if rowAt == nil or columnAt == nil or valueAt == nil then
    return source
  end

  local result: Table = {
    columns = { source.columns[rowAt] },
    numeric = { source.numeric[rowAt] },
    isTime = { source.isTime[rowAt] },
    rows = {},
    raw = {},
  }
  local rowNumbers: { [string]: number? }, columnNumbers: { [string]: number? } = {}, {}

  for r, cells in source.rows do
    turns.breathe()
    local rowName, columnName = cells[rowAt], cells[columnAt]
    local row = rowNumbers[rowName] or #result.rows + 1
    local column = columnNumbers[columnName] or #result.columns + 1

    if rowNumbers[rowName] == nil then
      rowNumbers[rowName] = row
      result.rows[row], result.raw[row] = { rowName }, { source.raw[r][rowAt] }
    end

    if columnNumbers[columnName] == nil then
      columnNumbers[columnName] = column
      result.columns[column], result.numeric[column] = columnName, source.numeric[valueAt]
      result.isTime[column] = false
    end

    result.rows[row][column], result.raw[row][column] = cells[valueAt], source.raw[r][valueAt]
  end

  for _, cells in result.rows do
    for c = 1, #result.columns do
      cells[c] = cells[c] or ""
    end

    turns.breathe()
  end

  return result
end

-- The columns that stay, in their final order.
local function keptColumns(source: Table, options: any): { number }
  local excluded, order = util.asTable(options.excludeByName), util.asTable(options.indexByName)
  local kept: { number } = {}

  for c, name in source.columns do
    if excluded[name] ~= true then
      table.insert(kept, c)
    end
  end

  table.sort(kept, function(a: number, b: number)
    local left = tonumber(order[source.columns[a]]) or a - 1
    local right = tonumber(order[source.columns[b]]) or b - 1

    return if left == right then a < b else left < right
  end)

  return kept
end

local function organize(source: Table, options: any): Table
  return M.pick(source, keptColumns(source, options), util.asTable(options.renameByName))
end

local TRANSFORMS: { [string]: ((Table, any) -> Table)? } = {
  groupingToMatrix = toMatrix,
  organize = organize,
}

function M.isSupported(id: any): boolean
  return TRANSFORMS[id] ~= nil
end

function M.apply(source: Table, transforms: { Transform }?): Table
  local result = source

  for _, entry in transforms or {} do
    local transform = TRANSFORMS[entry.id]

    if transform then
      result = transform(result, util.asTable(entry.options))
    end
  end

  return result
end

return table.freeze(M)
