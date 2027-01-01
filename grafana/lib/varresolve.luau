--!strict
-- Query variables that the dashboard saved without options. Grafana runs their query in the browser
-- when the dashboard opens; without that, All became '' and Postgres rejected the query. This is the
-- pure part: what is missing, in which order, what to ask and how to read the answer.

local interpolate = require("./interpolate.luau")
local sqlguard = require("./sqlguard.luau")
local turns = require("../shared/turns.luau")
local types = require("./types.luau")
local util = require("./util.luau")

type Var = types.Var

export type Definition = {
  name: string,
  type: string,
  query: any,
  datasource: any,
  index: number, -- position in the dashboard; a variable depends only on earlier ones
}
export type Request = { path: string, body: any? }
type DatasourceRef = { uid: string?, type: string? }

local MAX_DEPTH = 20
local QUERY_FIELDS = table.freeze({ "rawSql", "query", "expr", "rawQuery" })
local REFERENCE_PATTERNS = table.freeze({ "%${([%w_]+)", "%[%[([%w_]+)", "%$([%w_]+)" })
local TEMP_REF = "tempvar"
local BREATHE_EVERY = 1024 -- values between two looks at the clock

local M = {}

function M.definitions(dashboard: any): { [string]: Definition? }
  local definitions: { [string]: Definition? } = {}

  for index, raw in util.asTable(util.asTable(util.asTable(dashboard).templating).list) do
    if type(raw) == "table" and type(raw.name) == "string" then
      definitions[raw.name] = {
        name = raw.name,
        type = tostring(raw.type or "custom"),
        query = raw.query,
        datasource = raw.datasource,
        index = index,
      }
    end
  end

  return definitions
end

local function hasOptions(var: Var): boolean
  for _, option in var.options or {} do
    if option ~= interpolate.ALL then
      return true
    end
  end

  return false
end

local function hasValue(var: Var): boolean
  for _, value in var.values do
    if value ~= "" then
      return true
    end
  end

  return false
end

-- Would this variable reach the query empty unless someone fetches its options?
function M.needsOptions(var: Var): boolean
  if hasOptions(var) then
    return false
  end

  if interpolate.isAll(var) then
    return var.allValue == nil or var.allValue == ""
  end

  return var.type == "query" and not hasValue(var)
end

-- The first variable, by name, that is still empty.
function M.emptyVar(vars: types.VarMap): string?
  local found: string? = nil

  for name, var in vars do
    if M.needsOptions(var) and (found == nil or name < found) then
      found = name
    end
  end

  return found
end

function M.queryText(definition: Definition): string?
  local query = definition.query

  if type(query) ~= "table" then
    return util.asText(query)
  end

  for _, field in QUERY_FIELDS do
    local text = util.asText(query[field])

    if text then
      return text
    end
  end

  return nil
end

-- Variable names mentioned in a text, without the $__builtins.
local function references(text: string?): { string }
  local names: { string } = {}

  for _, pattern in REFERENCE_PATTERNS do
    for name in string.gmatch(text or "", pattern) do
      if string.sub(name, 1, 2) ~= "__" and table.find(names, name) == nil then
        table.insert(names, name)
      end
    end
  end

  return names
end

-- The wanted variables plus the ones their queries mention, in dashboard order.
function M.plan(wanted: { string }, definitions: { [string]: Definition? }): { string }
  local places: { [string]: number? } = {}

  local function visit(name: string, depth: number)
    local definition = definitions[name]

    if places[name] or definition == nil or depth > MAX_DEPTH then
      return
    end

    places[name] = definition.index
    local source = definition.datasource
    local sourceText = util.asText(if type(source) == "table" then source.uid else source)

    for _, text in { M.queryText(definition) or "", sourceText or "" } do
      for _, reference in references(text) do
        visit(reference, depth + 1)
      end
    end
  end

  for _, name in wanted do
    visit(name, 0)
  end

  local order = {}

  for name in places do
    table.insert(order, name)
  end

  table.sort(order, function(a, b)
    return (places[a] or 0) < (places[b] or 0)
  end)

  return order
end

-- Which kind of variable query we can run on this data source.
function M.kind(dsType: string?): string?
  if sqlguard.isSql(dsType) then
    return "sql"
  end

  return if string.find(dsType or "", "prometheus", 1, true) then "prometheus" else nil
end

local function sqlRequest(text: string, datasource: DatasourceRef, fromMs: number, toMs: number): Request
  local query = {
    refId = TEMP_REF,
    datasource = datasource,
    rawSql = text,
    format = "table",
    rawQuery = true,
    editorMode = "code",
  }
  return {
    path = "/api/ds/query",
    body = { queries = { query }, from = string.format("%d", fromMs), to = string.format("%d", toMs) },
  }
end

-- label_values(label) or label_values(selector, label).
local function prometheusRequest(text: string, uid: string?, fromMs: number, toMs: number): (Request?, string?)
  local inner = string.match(text, "^%s*label_values%s*%((.*)%)%s*$")

  if inner == nil then
    return nil, "unsupported_query"
  end

  local selector, label = string.match(inner, "^(.*),%s*([%w_]+)%s*$")
  label = label or string.match(inner, "^%s*([%w_]+)%s*$")

  if label == nil then
    return nil, "unsupported_query"
  end

  if uid == nil then
    return nil, "datasource_unresolved"
  end

  local params = string.format("start=%d&end=%d", fromMs // 1000, toMs // 1000)
  local match = util.trim(selector or "")

  if match ~= "" then
    params ..= `&match%5B%5D={util.encodeUrl(match)}`
  end

  return { path = `/api/datasources/uid/{util.encodeUrl(uid)}/resources/api/v1/label/{label}/values?{params}` }, nil
end

-- `text` already has the other variables replaced.
function M.request(
  kind: string,
  text: string,
  datasource: DatasourceRef,
  fromMs: number,
  toMs: number
): (Request?, string?)
  if kind == "sql" then
    local problem = sqlguard.problem(text)

    if problem then
      return nil, problem
    end

    return sqlRequest(text, datasource, fromMs, toMs), nil
  end

  if kind == "prometheus" then
    return prometheusRequest(text, datasource.uid, fromMs, toMs)
  end

  return nil, "unsupported_datasource"
end

local function optionText(value: any): string?
  if type(value) == "number" and util.isWhole(value) then
    return string.format("%d", value)
  end

  return if value == nil or type(value) == "table" then nil else tostring(value)
end

local function firstResult(data: any): any
  local results = util.asTable(util.asTable(data).results)
  return util.asTable(results[TEMP_REF] or select(2, next(results)))
end

-- Values of the __value column, or of the first one.
local function frameValues(frame: any): any
  local fields = util.asTable(util.asTable(util.asTable(frame).schema).fields)
  local columns = util.asTable(util.asTable(util.asTable(frame).data).values)

  for i, field in fields do
    if util.asTable(field).name == "__value" then
      return util.asTable(columns[i])
    end
  end

  return util.asTable(columns[1])
end

-- The answer as distinct values, in the order they came.
function M.options(kind: string, data: any): { string }
  local lists: { any } = {}

  if kind == "prometheus" then
    lists[1] = util.asTable(util.asTable(data).data)
  else
    for _, frame in util.asTable(firstResult(data).frames) do
      table.insert(lists, frameValues(frame))
    end
  end

  local options, seen = {}, {}

  for _, list in lists do
    for i, value in list do
      if i % BREATHE_EVERY == 0 then
        turns.breathe()
      end

      local text = optionText(value)

      if text and not seen[text] then
        seen[text] = true
        table.insert(options, text)
      end
    end
  end

  return options
end

-- /api/ds/query answers 200 even when the query fails.
function M.responseError(data: any): string?
  return util.asText(firstResult(data).error)
end

-- Gives the variable its options. Without a saved value it takes All, or the first option.
function M.apply(var: Var, options: { string })
  var.options = options

  if hasValue(var) or interpolate.isAll(var) then
    return
  end

  if var.includeAll then
    var.values = { interpolate.ALL }
  elseif options[1] then
    var.values = { options[1] }
  end
end

return table.freeze(M)
