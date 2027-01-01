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
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local units = require("../lib/units.luau")
local util = require("../lib/util.luau")
local variables = require("./variables.luau")

type App = apps.App

export type Result = {
  model: types.Model?,
  error: string?,
  message: string?,
  var: string?, -- the variable that has no value
  varOptions: { [string]: { string }? }?,
  effective: card.Effective,
}

-- maxAgeMs > 0 accepts an answer that recent instead of asking again.
export type Options = { maxAgeMs: number }

type OnResult = (Result) -> ()

-- The width a card asks its data for, and how many columns it draws.
type Size = { read width: number, read buckets: number }

type Step = {
  app: App,
  card: types.Card,
  connection: types.Connection,
  effective: card.Effective,
  options: Options,
  fail: (kind: string?, message: string?, var: string?) -> (),
  done: OnResult,
}

-- The host ends a request at 30 seconds without saying why. A little less names the reason.
local QUERY_TIMEOUT_MS = 28000
local RESPONSE_TTL_MS = 60000
local MAX_KEPT_BYTES = 1024 * 1024 -- a larger answer is asked again
local FULL_SPAN = 2
local WIDE: Size = table.freeze({ width = 760, buckets = 240 })
local NARROW: Size = table.freeze({ width = 380, buckets = 120 })

local M = {}

local function localOffsetMs(): number
  local now = os.time()
  return timerange.offsetBetween(os.date("*t", now), os.date("!*t", now))
end

local function resolveRange(effective: card.Effective): timerange.Span?
  local span = timerange.resolve(effective.from, effective.to, noctalia.nowMs(), localOffsetMs())
  local shiftMs = (util.parseDuration(effective.spec.timeShift) or 0) * 1000

  if span == nil then
    return nil
  end

  return { fromMs = span.fromMs - shiftMs, toMs = span.toMs - shiftMs }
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
  local key = `{connection.id}:{text}`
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

    if response.ok and options.maxAgeMs > 0 and (response.bytes or 0) <= MAX_KEPT_BYTES then
      app.responses[key] = { at = noctalia.nowMs(), data = response }
    end

    for _, callback in callbacks do
      turns.add(app.turns, function()
        callback(response)
      end, function(message)
        callback({ ok = false, status = 0, error = "internal", message = message })
      end)
    end
  end)
end

local function sizeOf(target: types.Card): Size
  return if target.span == FULL_SPAN then WIDE else NARROW
end

local function readAnswer(step: Step, response: client.Response, span: timerange.Span)
  if not response.ok then
    step.fail(response.error, response.message)
    return
  end

  local parsed = frames.parse(response.data)

  turns.add(step.app.turns, function()
    local modelOptions = { buckets = sizeOf(step.card).buckets, separator = units.separator() }
    local model = models.build(step.effective, parsed, span.fromMs, span.toMs, modelOptions)
    local isBroken = #parsed.errors > 0 and not models.hasData(model)
    step.done({
      model = if isBroken then nil else model,
      error = if isBroken then "query" else nil,
      message = if isBroken then parsed.errors[1] else nil,
      varOptions = variables.foundOptions(step.effective.vars),
      effective = step.effective,
    })
  end, function(message)
    step.fail("internal", message)
  end)
end

local function ask(step: Step, known: query.Datasources, span: timerange.Span)
  local width = sizeOf(step.card).width
  local body, failure = query.build(step.effective, known, span.fromMs, span.toMs, width)

  if body == nil then
    local problem: query.Failure = failure or { kind = "no_queries" }
    step.fail(problem.kind, if problem.var then "no_values" else nil, problem.var)

    return
  end

  runQuery(step.app, step.connection, body, step.options, function(response)
    readAnswer(step, response, span)
  end)
end

local function prepare(step: Step, known: query.Datasources)
  local effective = step.effective
  local span = resolveRange(effective)

  if span == nil then
    step.fail("bad_range", `{effective.from} → {effective.to}`)
    return
  end

  local job: variables.Job = {
    connection = step.connection,
    source = step.card.source,
    effective = effective,
    known = known,
    fromMs = span.fromMs,
    toMs = span.toMs,
  }

  variables.resolve(step.app, job, function(name, reason)
    if name then
      step.fail("var_unresolved", reason, name)
      return
    end

    -- Building the query takes a while when it is long.
    turns.add(step.app.turns, function()
      ask(step, known, span)
    end, function(message)
      step.fail("internal", message)
    end)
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
