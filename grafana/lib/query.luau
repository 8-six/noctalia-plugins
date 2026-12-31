--!strict
-- The body of /api/ds/query for a card.

local card = require("./card.luau")
local interpolate = require("./interpolate.luau")
local sqlguard = require("./sqlguard.luau")
local types = require("./types.luau")
local util = require("./util.luau")
local varresolve = require("./varresolve.luau")

export type Datasource = { uid: string, type: string?, name: string? }
export type Datasources = {
  byName: { [string]: Datasource? },
  byUid: { [string]: Datasource? },
  default: Datasource?,
  list: { Datasource },
}
export type Body = { queries: { any }, from: string, to: string }
export type Failure = { kind: string, var: string? }

local MIN_POINTS, MAX_POINTS = 100, 1500
local MIXED = "-- Mixed --"
local TEXT_FIELDS = table.freeze({ "rawSql", "expr", "query" })
local EXPRESSION = "__expr__"

-- Steps that Grafana would pick, in milliseconds.
local NICE_INTERVALS = table.freeze({
  10,
  20,
  50,
  100,
  200,
  500,
  1000,
  2000,
  5000,
  10000,
  15000,
  20000,
  30000,
  60000,
  120000,
  300000,
  600000,
  900000,
  1200000,
  1800000,
  3600000,
  7200000,
  10800000,
  21600000,
  43200000,
  86400000,
  604800000,
  2592000000,
})

local M = {}

local function fromVariable(reference: string, vars: types.VarMap, known: Datasources): Datasource?
  local name = string.match(reference, "^%${?([%w_]+)}?$")
  local var = if name then vars[name] else nil
  local value = if var then var.values[1] else nil

  if value == nil then
    return nil
  end

  if value == "default" then
    return known.default
  end

  return known.byUid[value] or known.byName[value] or { uid = value }
end

local function byName(reference: string, vars: types.VarMap, known: Datasources): Datasource?
  if string.sub(reference, 1, 1) == "$" then
    return fromVariable(reference, vars, known)
  end

  return known.byUid[reference] or known.byName[reference] or { uid = reference }
end

-- A reference is missing (default), a name, a uid, a $variable or { uid, type }.
function M.resolveDatasource(reference: any, vars: types.VarMap, known: Datasources): Datasource?
  if type(reference) == "string" then
    return byName(reference, vars, known)
  end

  if type(reference) ~= "table" then
    return known.default
  end

  local uid, dsType = util.asText(reference.uid), util.asText(reference.type)

  if uid == EXPRESSION or dsType == EXPRESSION then
    return { uid = EXPRESSION, type = EXPRESSION }
  end

  if uid then
    local found = byName(uid, vars, known)
    return if found then { uid = found.uid, type = found.type or dsType, name = found.name } else nil
  end

  for _, source in known.list do
    if source.type == dsType then
      return source
    end
  end

  return known.default
end

local function niceInterval(rawMs: number): number
  for _, interval in NICE_INTERVALS do
    if interval >= rawMs then
      return interval
    end
  end

  return NICE_INTERVALS[#NICE_INTERVALS]
end

local function intervalText(ms: number): string
  return if ms < 1000 then `{ms}ms` else util.formatDuration(ms // 1000)
end

local function targetReference(target: any, spec: types.Spec): any
  local own = target.datasource
  local isEmpty = type(own) == "table" and own.uid == nil and own.type == nil

  if own ~= nil and not isEmpty then
    return own
  end

  local panelSource = spec.datasource
  local isMixed = type(panelSource) == "table" and panelSource.uid == MIXED

  return if isMixed then nil else panelSource
end

-- `width` is the drawing width in pixels. A variable we could not resolve stops the query: an empty
-- value would reach the database as ''.
function M.build(
  effective: card.Effective,
  known: Datasources,
  fromMs: number,
  toMs: number,
  width: number
): (Body?, Failure?)
  local spec = effective.spec

  if #spec.targets == 0 then
    return nil, { kind = "no_queries" }
  end

  local empty = varresolve.emptyVar(effective.vars)

  if empty then
    return nil, { kind = "var_unresolved", var = empty }
  end

  local points = spec.maxDataPoints or math.clamp(math.floor(width), MIN_POINTS, MAX_POINTS)
  local minimum = util.parseDuration((string.gsub(spec.interval or "", "^>", ""))) or 0
  local intervalMs = niceInterval(math.max((toMs - fromMs) / points, minimum * 1000))
  local builtins = interpolate.builtins(fromMs, toMs, intervalMs, intervalText(intervalMs))
  local queries = table.create(#spec.targets)

  for i, target in spec.targets do
    local source = M.resolveDatasource(targetReference(target, spec), effective.vars, known)

    if source == nil then
      return nil, { kind = "datasource_unresolved" }
    end

    local context: interpolate.Context = { vars = effective.vars, dsType = source.type, builtins = builtins }
    local query = interpolate.deep(target, context)
    local problem = sqlguard.problemOf(query, source.type)

    if problem then
      return nil, { kind = problem }
    end

    query.datasource = { uid = source.uid, type = source.type }
    query.refId = target.refId or string.char(string.byte("A") + i - 1)
    query.intervalMs = intervalMs
    query.maxDataPoints = points
    queries[i] = query
  end

  return { queries = queries, from = string.format("%d", fromMs), to = string.format("%d", toMs) }, nil
end

-- The part of a target that a person edits.
function M.textFromTarget(target: any): string
  local fields = util.asTable(target)

  for _, field in TEXT_FIELDS do
    local text = util.asText(fields[field])

    if text then
      return text
    end
  end

  return noctalia.json.encode(target, true) or ""
end

-- What the user typed: a JSON target, or text for the source's main field. SQL answers as a table
-- unless the card draws lines, because then every query needs a time column.
function M.targetFromText(raw: any, kind: string?): any?
  if type(raw) == "table" then
    return raw
  end

  local text = util.trim(tostring(raw or ""))

  if text == "" then
    return nil
  end

  local target = if string.sub(text, 1, 1) == "{" then noctalia.json.decode(text) else nil

  if type(target) ~= "table" then
    target = { expr = text, rawSql = text, rawQuery = true, editorMode = "code" }
    target.format = if kind == nil or kind == "timeseries" then "time_series" else "table"
  end

  target.refId = target.refId or "A"

  return target
end

return table.freeze(M)
