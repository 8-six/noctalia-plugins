--!strict
-- Refuses SQL that could write. It reads words, not grammar, so a refusal is certain only of what it names: the
-- account of the data source is what really keeps a database from changes.

export type Problem = "sql_write" | "sql_several"

type Mode = { hasBackslash: boolean }

local READS: { [string]: boolean? } =
  { select = true, with = true, show = true, explain = true, describe = true, desc = true }
-- Also inside a statement that begins as a read: a CTE that deletes, EXPLAIN ANALYZE, SELECT ... INTO, FOR UPDATE.
local WRITES: { [string]: boolean? } =
  { insert = true, update = true, delete = true, merge = true, truncate = true, drop = true, alter = true, into = true }
local SQL_TYPES =
  table.freeze({ "postgres", "mysql", "mssql", "sqlite", "clickhouse", "oracle", "duckdb", "snowflake" })
-- Databases disagree on whether a backslash escapes a quote, so both readings have to be clean.
local MODES: { Mode } = { { hasBackslash = false }, { hasBackslash = true } }

local M = {}

-- Is this the type of a data source that takes SQL?
function M.isSql(datasourceType: string?): boolean
  local kind = string.lower(datasourceType or "")

  for _, name in SQL_TYPES do
    if string.find(kind, name, 1, true) then
      return true
    end
  end

  return false
end

-- The place after the quote that ends the text begun at `start`.
local function afterQuote(sql: string, start: number, mode: Mode): number
  local quote = string.sub(sql, start, start)
  local at = start + 1

  while at <= #sql do
    local character = string.sub(sql, at, at)

    if character == "\\" and mode.hasBackslash then
      at += 1
    elseif character == quote then
      return at + 1
    end

    at += 1
  end

  return at
end

-- The place after a comment that begins here, or nil. What MySQL runs (`/*!`) and a `--` that it subtracts stay.
local function afterComment(sql: string, start: number): number?
  local ending = if string.find(sql, "^%-%-%s", start)
    then "\n"
    elseif string.find(sql, "^/%*[^!]", start) then "*/"
    else nil

  if ending == nil then
    return nil
  end

  local _, last = string.find(sql, ending, start + 2, true)

  return (last or #sql) + 1
end

-- The statement without its texts, quoted names and comments.
local function bare(sql: string, mode: Mode): string
  local parts: { string } = {}
  local at = 1

  while at <= #sql do
    local character = string.sub(sql, at, at)
    local isQuote = character == "'" or character == '"' or character == "`"
    local following = if isQuote then afterQuote(sql, at, mode) else afterComment(sql, at)

    table.insert(parts, if following then " " else character)
    at = following or at + 1
  end

  return table.concat(parts)
end

local function problemIn(statement: string): Problem?
  if string.find(statement, ";%s*[^%s;]") then
    return "sql_several"
  end

  local first = string.match(statement, "^[%s%(]*(%a+)") or ""

  if not READS[string.lower(first)] then
    return "sql_write"
  end

  for before, word in string.gmatch(` {statement}`, "([^%w_])([%a_][%w_]*)") do
    -- `t.update` is a column.
    if before ~= "." and word and WRITES[string.lower(word)] then
      return "sql_write"
    end
  end

  return nil
end

-- What is wrong with the statement, or nil when it only reads.
function M.problem(sql: string): Problem?
  for _, mode in MODES do
    local problem = problemIn(bare(sql, mode))

    if problem then
      return problem
    end
  end

  return nil
end

-- The same for a query of Grafana. A query typed for another language carries its text in `rawSql` too.
function M.problemOf(target: any, datasourceType: string?): Problem?
  local sql = target.rawSql

  if type(sql) ~= "string" or (sql == target.expr and not M.isSql(datasourceType)) then
    return nil
  end

  return M.problem(sql)
end

return table.freeze(M)
