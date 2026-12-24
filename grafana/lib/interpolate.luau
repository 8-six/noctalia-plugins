--!strict
-- Replaces dashboard variables in a query, as Grafana's front end does before /api/ds/query:
--   $var  ${var}  ${var:format}  [[var]]  [[var:format]]

local types = require("./types.luau")
local util = require("./util.luau")

type Var = types.Var

export type Context = { vars: { [string]: Var? }, dsType: string?, builtins: { [string]: string? } }
type Formatter = (values: { string }, isList: boolean) -> string

local ALL = "$__all"
local MIN_RATE_SECONDS = 60
local RATE_INTERVALS = 4

-- Fields that hold references, never query text.
local SKIPPED: { [string]: boolean } = { datasource = true, refId = true, key = true }

-- First match wins; anything else uses glob.
local DEFAULT_FORMATS = table.freeze({
  { match = "prometheus", format = "regex" },
  { match = "loki", format = "regex" },
  { match = "influx", format = "regex" },
  { match = "mysql", format = "sqlstring" },
  { match = "postgres", format = "sqlstring" },
  { match = "mssql", format = "sqlstring" },
  { match = "oracle", format = "sqlstring" },
  { match = "clickhouse", format = "sqlstring" },
  { match = "elasticsearch", format = "lucene" },
  { match = "opensearch", format = "lucene" },
})

-- What each format sends when All has no known options.
local EMPTY_VALUES: { [string]: string? } = { regex = ".*", glob = "*", sqlstring = "''", singlequote = "''" }

local M = { ALL = ALL }

function M.isAll(var: Var): boolean
  return table.find(var.values, ALL) ~= nil or table.find(var.values, "__all") ~= nil
end

local function defaultFormat(dsType: string?): string
  for _, entry in DEFAULT_FORMATS do
    if string.find(dsType or "", entry.match, 1, true) then
      return entry.format
    end
  end

  return "glob"
end

local function escapeWith(pattern: string, replacement: string): (string) -> string
  return function(value: string): string
    return (string.gsub(value, pattern, replacement))
  end
end

local function mapConcat(values: { string }, separator: string, map: (string) -> string): string
  local parts = table.create(#values)

  for i, value in values do
    parts[i] = map(value)
  end

  return table.concat(parts, separator)
end

local function quoted(quote: string, escape: (string) -> string): Formatter
  return function(values)
    return mapConcat(values, ",", function(value)
      return `{quote}{escape(value)}{quote}`
    end)
  end
end

local function joined(separator: string): Formatter
  return function(values)
    return table.concat(values, separator)
  end
end

local escapeRegex = escapeWith("[%.%*%+%?%^%$%(%)%[%]%{%}%|\\/]", "\\%0")

local escapeRegexQuotes = escapeWith("[\\']", "\\%0")

local escapeSql = escapeWith("'", "''")

local escapeLucene = escapeWith('[%+%-&|!%(%){}%[%]%^"~%*%?:\\/ ]', "\\%0")

local escapeDoubleQuote = escapeWith('"', '\\"')

local quoteSql = quoted("'", escapeSql)

local quoteJson = quoted('"', escapeWith('[\\"]', "\\%0"))

local function globbed(values: { string }): string
  return if #values == 1 then values[1] else `\{{table.concat(values, ",")}}`
end

local FORMATTERS: { [string]: Formatter? } = {
  csv = joined(","),
  raw = joined(","),
  text = joined(","),
  pipe = joined("|"),
  singlequote = quoted("'", escapeWith("'", "\\'")),
  doublequote = quoted('"', escapeDoubleQuote),
  json = function(values, isList)
    return `[{quoteJson(values, isList)}]`
  end,
  percentencode = function(values)
    return util.encodeUrl(table.concat(values, ","))
  end,
  regex = function(values, isList)
    if not isList then
      return escapeRegexQuotes(values[1])
    end

    local pattern = mapConcat(values, "|", escapeRegex)

    return if #values == 1 then pattern else `({pattern})`
  end,
  sqlstring = function(values, isList)
    return if isList then quoteSql(values, isList) else escapeSql(values[1])
  end,
  lucene = function(values)
    if #values == 1 then
      return escapeLucene(values[1])
    end

    local terms = mapConcat(values, " OR ", function(value)
      return `"{escapeDoubleQuote(value)}"`
    end)

    return `({terms})`
  end,
  glob = globbed,
}

local function knownOptions(var: Var): { string }
  local known = {}

  for _, option in var.options or {} do
    if option ~= ALL and option ~= "All" then
      table.insert(known, option)
    end
  end

  return known
end

local function formatValue(var: Var, format: string?, dsType: string?): string
  local isAll = M.isAll(var)

  if isAll and var.allValue and var.allValue ~= "" then
    return var.allValue
  end

  local values = if isAll then knownOptions(var) else var.values
  local name = format or defaultFormat(dsType)

  if #values == 0 then
    return EMPTY_VALUES[name] or ""
  end

  local isList = #values > 1 or var.multi == true or var.includeAll == true

  return (FORMATTERS[name] or globbed)(values, isList)
end

local function lookup(context: Context, name: string, format: string?): string?
  if string.sub(name, 1, 2) == "__" then
    return context.builtins[name]
  end

  local var = context.vars[name]

  return if var then formatValue(var, util.asText(format), context.dsType) else nil
end

function M.text(text: string, context: Context): string
  if string.find(text, "[%$%[]") == nil then
    return text
  end

  -- `any`: the gsub type only knows patterns with one capture.
  local replace: any = function(name: string, format: string?): string?
    return lookup(context, name, format)
  end

  -- $name( is a data source macro such as $__timeFilter(...): it stays.
  local replaceBare: any = function(name: string, paren: string): string?
    return if paren == "" then lookup(context, name) else nil
  end

  local result = string.gsub(text, "%${([%w_]+):?(%w*)}", replace)
  result = string.gsub(result, "%[%[([%w_]+):?(%w*)%]%]", replace)

  return (string.gsub(result, "%$([%w_]+)(%(?)", replaceBare))
end

-- Interpolates every string inside a query target.
function M.deep(value: any, context: Context): any
  if type(value) == "string" then
    return M.text(value, context)
  end

  if type(value) ~= "table" then
    return value
  end

  local out: any = {}

  for k, v in value do
    out[k] = if SKIPPED[k] then v else M.deep(v, context)
  end

  return out
end

-- The $__variables that depend on the time range and the step.
function M.builtins(fromMs: number, toMs: number, intervalMs: number, intervalText: string): { [string]: string? }
  local rangeMs = toMs - fromMs
  local rangeSeconds = rangeMs // 1000

  return {
    __interval = intervalText,
    __interval_ms = string.format("%d", intervalMs),
    __rate_interval = `{math.max(RATE_INTERVALS * (intervalMs // 1000), MIN_RATE_SECONDS)}s`,
    __range = `{rangeSeconds}s`,
    __range_s = tostring(rangeSeconds),
    __range_ms = string.format("%d", rangeMs),
    __from = string.format("%d", fromMs),
    __to = string.format("%d", toMs),
  }
end

return table.freeze(M)
