--!strict
-- Runs the queries of dashboard variables that were saved without options, one after the other,
-- because each may use the values of the ones before it.

local apps = require("./app.luau")
local card = require("../lib/card.luau")
local client = require("./client.luau")
local dashboard = require("../lib/dashboard.luau")
local grafana = require("./grafana.luau")
local interpolate = require("../lib/interpolate.luau")
local query = require("../lib/query.luau")
local types = require("../lib/types.luau")
local varresolve = require("../lib/varresolve.luau")

type App = apps.App
type Var = types.Var

export type Job = {
  connection: types.Connection,
  source: types.Source,
  effective: card.Effective,
  known: query.Datasources,
  fromMs: number,
  toMs: number,
}

-- `name` and `reason` tell which variable has no value and why.
type OnResolved = (name: string?, reason: string?) -> ()
type OnOptions = (options: { string }?, reason: string?) -> ()

local TTL_MS = 10 * 60 * 1000
local TIMEOUT_MS = 20000
local STEP_MS, STEP_TEXT = 60000, "1m"
local MAX_OFFERED = 500 -- a longer list goes to every panel and nobody reads it

local M = {}

-- Variables with nothing to send come first in importance; the other query variables only get
-- their list so the editor can offer it.
local function wantedNames(vars: types.VarMap): ({ string }, boolean)
  local names: { string } = {}
  local isRequired = false

  for name, var in vars do
    local needs = varresolve.needsOptions(var)

    if needs or (var.type == "query" and #(var.options or {}) == 0) then
      table.insert(names, name)
      isRequired = isRequired or needs
    end
  end

  table.sort(names)

  return names, isRequired
end

local function withTemplating(app: App, job: Job, uid: string, onLoaded: (any?, string?) -> ())
  local key = `{job.connection.id}/{uid}`
  local cached = app.templating[key]

  if cached and noctalia.nowMs() - cached.at < TTL_MS then
    onLoaded(cached.data, nil)
    return
  end

  grafana.dashboard(app, job.connection, uid, function(loaded, failure)
    local fresh = app.templating[key]

    if loaded and fresh then
      onLoaded(fresh.data, nil)
    else
      onLoaded(nil, if failure then failure.message or failure.error else "dashboard")
    end
  end)
end

-- Builds the request of one variable, or says why it cannot be asked here.
local function buildRequest(
  job: Job,
  definition: varresolve.Definition,
  vars: types.VarMap
): (varresolve.Request?, string)
  local text = varresolve.queryText(definition)

  if text == nil then
    return nil, "no_query"
  end

  local source = query.resolveDatasource(definition.datasource, vars, job.known)

  if source == nil then
    return nil, "datasource_unresolved"
  end

  local kind = varresolve.kind(source.type)

  if kind == nil then
    return nil, "unsupported_datasource"
  end

  local builtins = interpolate.builtins(job.fromMs, job.toMs, STEP_MS, STEP_TEXT)
  local ready = interpolate.text(text, { vars = vars, dsType = source.type, builtins = builtins })
  local request, reason =
    varresolve.request(kind, ready, { uid = source.uid, type = source.type }, job.fromMs, job.toMs)

  return request, if request then kind else reason or "unsupported_query"
end

-- Each choice of the variables before it makes another list, and the service runs for days.
local function forgetOld(app: App)
  for key, cached in app.variableOptions do
    if cached and noctalia.nowMs() - cached.at >= TTL_MS then
      app.variableOptions[key] = nil
    end
  end
end

local function fetchOptions(
  app: App,
  job: Job,
  definition: varresolve.Definition,
  vars: types.VarMap,
  onOptions: OnOptions
)
  local request, kind = buildRequest(job, definition, vars)

  if request == nil then
    onOptions(nil, kind)
    return
  end

  local text = varresolve.queryText(definition) or ""
  local identity = noctalia.json.encode({ text, vars }) or text
  local key = `{job.connection.id}/{definition.name}/{identity}`
  local cached = app.variableOptions[key]

  if cached and noctalia.nowMs() - cached.at < TTL_MS then
    onOptions(cached.data, nil)
    return
  end

  local options: client.Options = { path = request.path, body = request.body, timeoutMs = TIMEOUT_MS }

  grafana.request(app, job.connection, options, function(response)
    local err = if response.ok then varresolve.responseError(response.data) else response.message or response.error

    if err then
      onOptions(nil, err)
      return
    end

    local found = varresolve.options(kind, response.data)
    forgetOld(app)
    app.variableOptions[key] = { at = noctalia.nowMs(), data = found }
    onOptions(found, nil)
  end)
end

-- Walks the plan. A variable that already has a value may fail: only its list is missing.
local function resolveInOrder(app: App, job: Job, order: { string }, templating: any, onResolved: OnResolved)
  local definitions = varresolve.definitions(templating)
  local vars: types.VarMap = {}

  for _, var in dashboard.variables(templating, job.source.urlVars) do
    vars[var.name] = var
  end

  for name, var in job.effective.vars do
    vars[name] = var -- the same table, so the card sees what is found
  end

  local function step(index: number)
    local name = order[index]

    if name == nil then
      onResolved(nil, nil)
      return
    end

    local var: Var?, definition = vars[name], definitions[name]
    local isKnown = var ~= nil and #(var.options or {}) > 0
    local isUnused = var ~= nil and job.effective.vars[name] == nil and not varresolve.needsOptions(var)

    if var == nil or definition == nil or definition.type ~= "query" or isKnown or isUnused then
      step(index + 1)
      return
    end

    fetchOptions(app, job, definition, vars, function(options, reason)
      if options then
        varresolve.apply(var, options)
      elseif varresolve.needsOptions(var) then
        onResolved(name, reason)
        return
      end

      step(index + 1)
    end)
  end

  step(1)
end

function M.resolve(app: App, job: Job, onResolved: OnResolved)
  local names, isRequired = wantedNames(job.effective.vars)
  local uid = job.source.uid

  if #names == 0 or uid == nil then
    onResolved(nil, nil)
    return
  end

  withTemplating(app, job, uid, function(templating, reason)
    if templating then
      local order = varresolve.plan(names, varresolve.definitions(templating))
      resolveInOrder(app, job, order, templating, onResolved)
    elseif isRequired then
      onResolved(names[1], reason)
    else
      onResolved(nil, nil)
    end
  end)
end

-- What the editor offers for each query variable.
function M.foundOptions(vars: types.VarMap): { [string]: { string }? }?
  local found: { [string]: { string }? } = {}

  for name, var in vars do
    if var.type == "query" and var.options and #var.options > 0 then
      found[name] = table.move(var.options, 1, math.min(#var.options, MAX_OFFERED), 1, {})
    end
  end

  return if next(found) ~= nil then found else nil
end

return table.freeze(M)
