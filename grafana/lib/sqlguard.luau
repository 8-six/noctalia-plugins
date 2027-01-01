--!strict
-- Refuses SQL that could write. It reads words, not grammar, so a refusal is certain only of what it names: the
-- account of the data source is what really keeps a database from changes.

local turns = require("../shared/turns.luau")

export type Problem = "sql_write" | "sql_several"

type Mode = { hasBackslash: boolean }
type Search = { sql: string, places: { [string]: number? } }

local READS: { [string]: boolean? } =
  { select = true, with = true, show = true, explain = true, describe = true, desc = true }
-- Also inside a statement that begins as a read: a CTE that deletes, EXPLAIN ANALYZE, SELECT ... INTO, FOR UPDATE.
local WRITES = table.freeze({ "insert", "update", "delete", "merge", "truncate", "drop", "alter", "into" })
local SQL_TYPES =
  table.freeze({ "postgres", "mysql", "mssql", "sqlite", "clickhouse", "oracle", "duckdb", "snowflake" })
-- Databases disagree on whether a backslash escapes a quote, so both readings have to be clean.
local MODES: { Mode } = { { hasBackslash = false }, { hasBackslash = true } }
local QUOTES: { [string]: boolean? } = { ["'"] = true, ['"'] = true, ["`"] = true }
local MARKS = table.freeze({ "'", '"', "`", "--", "/*" }) -- where a text, a quoted name or a comment may begin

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

-- The host looks at the clock at every step of a pattern and of a loop, and a query may be long: a variable with all of
-- its options takes many pages. So plain searches, which have no steps, lead from one mark to the next.
local function search(sql: string): Search
  return { sql = sql, places = {} }
end

-- Where `mark` comes next, from `at` on. It remembers, because one that is far away is asked for again and again.
local function place(self: Search, mark: string, at: number): number
  local known = self.places[mark]

  if known == nil or known < at then
    known = string.find(self.sql, mark, at, true) or math.huge
    self.places[mark] = known
  end

  return known :: number
end

-- The place after the quote that ends the text begun at `start`.
local function afterQuote(self: Search, start: number, mode: Mode): number
  local quote = string.sub(self.sql, start, start)
  local at = start + 1

  while mode.hasBackslash and place(self, "\\", at) < place(self, quote, at) do
    at = place(self, "\\", at) + 2
  end

  return math.min(place(self, quote, at), #self.sql) + 1
end

-- The place after a comment that begins here, or nil. What MySQL runs (`/*!`) and a `--` that it subtracts stay.
local function afterComment(self: Search, start: number): number?
  local ending = if string.find(self.sql, "^%-%-%s", start)
    then "\n"
    elseif string.find(self.sql, "^/%*[^!]", start) then "*/"
    else nil

  if ending == nil then
    return nil
  end

  return math.min(place(self, ending, start + 2) + #ending - 1, #self.sql) + 1
end

-- The statement without its texts, quoted names and comments.
local function bare(sql: string, mode: Mode): string
  local self = search(sql)
  local parts: { string } = {}
  local copied, at = 0, 1 -- how much of `sql` is in `parts`, and where to look on

  while true do
    local first = math.huge

    for _, mark in MARKS do
      first = math.min(first, place(self, mark, at))
    end

    if first == math.huge then
      break
    end

    local isQuote = QUOTES[string.sub(sql, first, first)]
    local following = if isQuote then afterQuote(self, first, mode) else afterComment(self, first)

    if following then
      table.insert(parts, string.sub(sql, copied + 1, first - 1))
      table.insert(parts, " ")
      copied = following - 1
    end

    at = following or first + 1
    turns.breathe()
  end

  table.insert(parts, string.sub(sql, copied + 1))

  return table.concat(parts)
end

-- Is this word in the statement by itself? `t.update` is a column. Both are in lower case.
local function hasWord(statement: string, word: string): boolean
  local first = string.find(statement, word, 1, true)

  while first do
    local after = first + #word
    local isPart = string.find(statement, "^[%w_]", after) ~= nil
      or first > 1 and string.find(statement, "^[%w_%.]", first - 1) ~= nil

    if not isPart then
      return true
    end

    first = string.find(statement, word, after, true)
    turns.breathe()
  end

  return false
end

local function problemIn(statement: string): Problem?
  local ending = string.find(statement, ";", 1, true)

  if ending and string.find(statement, "[^%s;]", ending) then
    return "sql_several"
  end

  local lower = string.lower(statement)

  if not READS[string.match(lower, "^[%s%(]*(%a+)") or ""] then
    return "sql_write"
  end

  for _, word in WRITES do
    if hasWord(lower, word) then
      return "sql_write"
    end
  end

  return nil
end

-- What is wrong with the statement, or nil when it only reads.
function M.problem(sql: string): Problem?
  -- Without a backslash both read the same.
  local last = if string.find(sql, "\\", 1, true) then #MODES else 1

  for i = 1, last do
    local mode = MODES[i]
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
