--!strict
-- From a card to the model it draws: data sources, time range, variables, query, frames, model.
-- Knows nothing about schedules or publishing, so a preview uses it too.

local apps = require("./app.luau")
local card = require("../lib/card.luau")
local client = require("./client.luau")
local frames = require("../lib/frames.luau")
local grafana = require("./grafana.luau")
local models = require("../lib/model.luau")
local query = require("../lib/query.luau")
local timerange = require("../lib/timerange.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")
local variables = require("./variables.luau")

type App = apps.App

export type Result = {
  model: types.Model?,
  error: string?,
  message: string?,
  var: string?, -- the variable that has no value
  varOptions: { [string]: { string } }?,
  effective: card.Effective,
}
export type OnResult = (Result) -> ()

-- maxAgeMs > 0 accepts an answer that recent instead of asking again.
export type Options = { maxAgeMs: number }

-- The host ends a request at 30 seconds without saying why. A little less names the reason.
local QUERY_TIMEOUT_MS = 28000
local RESPONSE_TTL_MS = 60000
local FULL_SPAN = 2
local WIDE = table.freeze({ width = 760, buckets = 240 })
local NARROW = table.freeze({ width = 380, buckets = 120 })

local M = {}

local function localOffsetMs(): number
  local now = os.time()
  local utc: any = os.date("!*t", now)
  utc.isdst = false

  return (now - os.time(utc)) * 1000
end

function M.separator(): string
  return if noctalia.tr("fmt.decimal_sep") == "," then "," else "."
end

local function resolveRange(effective: card.Effective): (number?, number?)
  local fromMs, toMs = timerange.resolve(effective.from, effective.to, noctalia.nowMs(), localOffsetMs())
  local shiftMs = (util.parseDuration(effective.spec.timeShift) or 0) * 1000

  if fromMs == nil or toMs == nil then
    return nil, nil
  end

  return fromMs - shiftMs, toMs - shiftMs
end

local function forgetOldResponses(app: App)
  local now = noctalia.nowMs()

  for key, entry in app.responses do
    if now - entry.at > RESPONSE_TTL_MS then
      app.responses[key] = nil
    end
  end
end

-- Cards with the same query share one request.
local function runQuery(
  app: App,
  connection: types.Connection,
  body: query.Body,
  options: Options,
  onResponse: client.OnResponse
)
  local text = noctalia.json.encode(if options.maxAgeMs > 0 then body.queries else body) or ""
  local key = `{connection.id}:{util.hash(text)}:{#text}`
  local recent = app.responses[key]

  if recent and noctalia.nowMs() - recent.at < options.maxAgeMs then
    onResponse(recent.data)
    return
  end

  local waiting = app.sharedQueries[key]

  if waiting then
    table.insert(waiting, onResponse)
    return
  end

  local callbacks: { client.OnResponse } = { onResponse }
  app.sharedQueries[key] = callbacks
  local request: client.Options = { path = "/api/ds/query", body = body, timeoutMs = QUERY_TIMEOUT_MS }

  grafana.request(app, connection, request, function(response)
    app.sharedQueries[key] = nil
    forgetOldResponses(app)

    if response.ok and options.maxAgeMs > 0 then
      app.responses[key] = { at = noctalia.nowMs(), data = response }
    end

    for _, callback in callbacks do
      callback(response)
    end
  end)
end

type Step = {
  app: App,
  card: types.Card,
  connection: types.Connection,
  effective: card.Effective,
  options: Options,
  fail: (kind: string?, message: string?, var: string?) -> (),
  done: OnResult,
}

local function readAnswer(step: Step, response: client.Response, fromMs: number, toMs: number)
  if not response.ok then
    step.fail(response.error, response.message)
    return
  end

  local parsed = frames.parse(response.data)
  local size = if step.card.span == FULL_SPAN then WIDE else NARROW
  local modelOptions = { buckets = size.buckets, separator = M.separator() }
  local model = models.build(step.effective, parsed, fromMs, toMs, modelOptions)
  local isBroken = #parsed.errors > 0 and not models.hasData(model)
  step.done({
    model = if isBroken then nil else model,
    error = if isBroken then "query" else nil,
    message = if isBroken then parsed.errors[1] else nil,
    varOptions = variables.foundOptions(step.effective.vars),
    effective = step.effective,
  })
end

local function ask(step: Step, known: query.Datasources, fromMs: number, toMs: number)
  local size = if step.card.span == FULL_SPAN then WIDE else NARROW
  local body, failure = query.build(step.effective, known, fromMs, toMs, size.width)

  if body == nil then
    local problem: query.Failure = failure or { kind = "no_queries" }
    step.fail(problem.kind, if problem.var then "no_values" else nil, problem.var)

    return
  end

  runQuery(step.app, step.connection, body, step.options, function(response)
    readAnswer(step, response, fromMs, toMs)
  end)
end

local function prepare(step: Step, known: query.Datasources)
  local effective = step.effective
  local fromMs, toMs = resolveRange(effective)

  if fromMs == nil or toMs == nil then
    step.fail("bad_range", `{effective.from} → {effective.to}`)
    return
  end

  local job: variables.Job = {
    connection = step.connection,
    source = step.card.source,
    effective = effective,
    known = known,
    fromMs = fromMs,
    toMs = toMs,
  }

  variables.resolve(step.app, job, function(name, reason)
    if name then
      step.fail("var_unresolved", reason, name)
    else
      ask(step, known, fromMs, toMs)
    end
  end)
end

function M.load(app: App, target: types.Card, options: Options, onResult: OnResult)
  local effective = card.effective(target)

  if effective.spec.type == "text" then
    onResult({ model = models.text(effective, noctalia.nowMs()), effective = effective })
    return
  end

  local function fail(kind: string?, message: string?, var: string?)
    onResult({ error = kind or "unknown", message = message, var = var, effective = effective })
  end

  local connection = apps.findConnection(app, target.connection)

  if connection == nil then
    fail("no_connection")
    return
  end

  local paused = app.authStopped[connection.id]

  if paused then
    fail(paused)
    return
  end

  local step: Step = {
    app = app,
    card = target,
    connection = connection,
    effective = effective,
    options = options,
    fail = fail,
    done = onResult,
  }

  grafana.datasources(app, connection, function(known, failure)
    if known then
      prepare(step, known)
    else
      fail(if failure then failure.error else nil, if failure then failure.message else nil)
    end
  end)
end

return table.freeze(M)
