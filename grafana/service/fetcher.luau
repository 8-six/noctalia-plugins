--!strict
-- Decides when each card is fetched. A card is fetched only while something shows it; failures wait
-- longer each time, and a refused login pauses its connection so the account is not locked.

local alerts = require("./alerts.luau")
local apps = require("./app.luau")
local cache = require("./cache.luau")
local cardlib = require("../lib/card.luau")
local client = require("./client.luau")
local pipeline = require("./pipeline.luau")
local timerange = require("../lib/timerange.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local warnings = require("./warnings.luau")

type App = apps.App
type Card = types.Card
type Runtime = apps.Runtime
type Failure = { read error: string?, read message: string?, read var: string? }

local MAX_STARTS_PER_TICK = 6
local SUBSCRIPTION_MS = 95000 -- three missed heartbeats
local UNSEEN_MS = 60000 -- between two readings of a card that only has a limit to watch
local MANUAL_WINDOW_MS = 15000
local FIRST_RETRY_SECONDS, MAX_RETRY_SECONDS = 30, 900
local DEFAULT_MIN_REFRESH_SECONDS = 10
local RESUME_DELAY_MS = 5000
local PAUSING_ERRORS: { [string]: boolean } = { auth = true, forbidden = true, secret_missing = true }
local NETWORK_ERRORS: { [string]: boolean } = { transport = true, timeout = true, offline = true }

local M = {}

local function retryDelayMs(failures: number): number
  return math.min(MAX_RETRY_SECONDS, FIRST_RETRY_SECONDS * 2 ^ math.max(0, failures - 1)) * 1000
end

local function recordFailure(app: App, card: Card, runtime: Runtime, failure: Failure)
  local kind = failure.error or "unknown"
  runtime.status = "error"
  runtime.errorKind, runtime.error, runtime.errorVar = kind, failure.message, failure.var
  runtime.failures += 1
  runtime.nextAt = noctalia.nowMs() + retryDelayMs(runtime.failures)

  if kind == "no_connection" then
    runtime.nextAt = math.huge
  end

  if not PAUSING_ERRORS[kind] then
    return
  end

  runtime.nextAt = math.huge
  apps.pause(app, card.connection, kind)
end

local function recordSuccess(runtime: Runtime, result: pipeline.Result)
  local now = noctalia.nowMs()
  local effective = result.effective
  runtime.status, runtime.failures, runtime.isStale = "ok", 0, false
  runtime.errorKind, runtime.error, runtime.errorVar = nil, nil, nil
  runtime.model, runtime.fetchedAt = result.model, now
  runtime.varOptions = result.varOptions
  local minimum = apps.setting("min_refresh_seconds", DEFAULT_MIN_REFRESH_SECONDS)
  local isLive = effective.spec.type ~= "text" and timerange.isRelative(effective.from, effective.to)
  runtime.nextAt = if isLive then now + math.max(effective.refreshSeconds, minimum) * 1000 else math.huge
end

local function fetch(app: App, card: Card)
  local runtime = apps.runtimeOf(app, card.id)

  if runtime.isFetching then
    return
  end

  runtime.isFetching = true
  apps.publishLoading(app)

  pipeline.load(app, card, { maxAgeMs = 0 }, function(result)
    -- The card was deleted in the meantime.
    if app.runtime[card.id] ~= runtime then
      return
    end

    runtime.isFetching = false
    apps.publishLoading(app)

    if result.model then
      recordSuccess(runtime, result)
      warnings.check(app, card, result.model)
    else
      recordFailure(app, card, runtime, result)
    end

    apps.publishCard(app, card.id)
    apps.publishStatus(app)

    -- Last, because a large model is slow to write and the card can do without.
    if result.model then
      turns.add(app.turns, function()
        cache.write(app, card.id)
      end)
    end
  end)
end

-- In a turn of its own, since building a query can take a while.
local function queue(app: App, card: Card)
  turns.add(app.turns, function()
    fetch(app, card)
  end, function(message)
    local runtime = apps.runtimeOf(app, card.id)
    runtime.isFetching = false
    apps.publishLoading(app)
    recordFailure(app, card, runtime, { error = "internal", message = message })
    apps.publishCard(app, card.id)
  end)
end

local function isPanelOpen(app: App, now: number): boolean
  for _, untilMs in app.openUntil do
    if untilMs > now then
      return true
    end
  end

  return false
end

-- A card that nothing shows is read only for the limit it watches.
local function isWanted(app: App, card: Card, runtime: Runtime, now: number): boolean
  return (app.subscribers[card.id] or 0) > now or (card.warn ~= nil and now - (runtime.fetchedAt or 0) >= UNSEEN_MS)
end

-- One pass over the grid: starts the cards that are due and wanted.
function M.tick(app: App)
  local now = noctalia.nowMs()
  client.tick(app.client, now)
  local isAnyOpen = isPanelOpen(app, now)
  local started = 0

  for _, id in app.config.layout.order do
    if started >= MAX_STARTS_PER_TICK then
      return
    end

    local runtime = apps.runtimeOf(app, id)
    local isDue = not runtime.isFetching and now >= runtime.nextAt
    local card = if isDue then cardlib.find(app.config.cards, id) else nil

    if card and (isAnyOpen or isWanted(app, card, runtime, now)) then
      started += 1
      queue(app, card)
    end
  end
end

-- "Refresh now" for one card, or for all without an id. It also retries a paused login.
function M.refresh(app: App, id: string?)
  local isEvery = id == nil or id == "" or id == "all"
  local untilMs = noctalia.nowMs() + MANUAL_WINDOW_MS
  local hasResumed = false

  for _, card in app.config.cards do
    if not isEvery and card.id ~= id then
      continue
    end

    apps.schedule(app, card.id)
    app.subscribers[card.id] = math.max(app.subscribers[card.id] or 0, untilMs)

    if app.authStopped[card.connection] then
      app.authStopped[card.connection] = nil
      hasResumed = true
    end
  end

  if isEvery then
    alerts.refresh(app, 0)
  end

  if hasResumed then
    apps.publishConfig(app)
  end
end

-- A widget or panel says which cards it shows. Returns true when a panel has just opened.
function M.heartbeat(app: App, value: any): boolean
  if type(value) ~= "table" then
    return false
  end

  local now = noctalia.nowMs()
  local hasJustOpened = false

  if value.open ~= nil then
    local wasOpen = apps.isOpen(app, value.id)
    app.openUntil[value.id] = if value.open then now + SUBSCRIPTION_MS else 0
    hasJustOpened = value.open and not wasOpen
  end

  for _, id in value.cards or {} do
    app.subscribers[id] = now + SUBSCRIPTION_MS

    if value.refresh then
      M.refresh(app, id)
    end
  end

  return hasJustOpened
end

-- After suspend the network may still be coming back.
function M.resume(app: App)
  local at = noctalia.nowMs() + RESUME_DELAY_MS
  alerts.refresh(app, RESUME_DELAY_MS)

  for _, runtime in app.runtime do
    runtime.failures = 0

    if runtime.nextAt < math.huge or NETWORK_ERRORS[runtime.errorKind or ""] then
      runtime.nextAt = at
    end
  end
end

return table.freeze(M)
