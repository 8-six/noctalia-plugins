--!strict
-- The service's state, and what it publishes. The other modules are functions over an `App`.

local client = require("./client.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local query = require("../lib/query.luau")
local secrets = require("./secrets.luau")
local store = require("./store.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type Card = types.Card
type Connection = types.Connection

-- What the service knows about a card while it runs.
export type Runtime = {
  status: types.CardStatus,
  failures: number,
  nextAt: number, -- when to fetch again; math.huge waits for a request
  isFetching: boolean,
  isStale: boolean, -- the model came from the disk cache
  errorKind: string?,
  error: string?,
  errorVar: string?,
  varOptions: { [string]: { string }? }?,
  fetchedAt: number?,
  model: types.Model?,
}

-- What the service knows about the alerts of a connection.
export type Watch = {
  nextAt: number,
  failures: number,
  isFetching: boolean,
  hasRead: boolean, -- once, so that what comes next is news
  firing: { [string]: types.Alert? }, -- at the last reading
  list: { types.Alert },
  normal: number,
  problem: string?,
}

export type App = {
  version: string,
  startedAt: number,
  config: types.Config,
  warning: string?,
  isReadOnly: boolean,
  runtime: { [string]: Runtime? },
  subscribers: { [string]: number? }, -- card id to the time its last viewer expires
  openUntil: { [string]: number? }, -- panel to the time its heartbeat expires
  authStopped: { [string]: string? }, -- connection id to the error that paused it
  sharedQueries: { [string]: { client.OnResponse }? },
  responses: { [string]: Timed<any>? }, -- recent answers, for previews
  awaitingSources: { [string]: { OnSources }? }, -- by connection, while they are being read
  datasources: { [string]: Timed<query.Datasources>? },
  templating: { [string]: Timed<any>? }, -- "<connection>/<dashboard>" to its variables
  variableOptions: { [string]: Timed<{ string }>? },
  syncing: { [string]: boolean? },
  trash: { card: Card, index: number?, isInBar: boolean, at: number }?,
  watches: { [string]: Watch? }, -- by connection
  isPast: { [string]: boolean? }, -- cards over the limit they chose
  secrets: secrets.Vault,
  client: client.Client,
  turns: turns.Turns,
}

type OnSources = (query.Datasources?, client.Response?) -> ()
type Timed<T> = { at: number, data: T }

local M = {}

function M.new(version: string, queue: turns.Turns): App
  return {
    version = version,
    startedAt = noctalia.nowMs(),
    config = store.defaults(),
    isReadOnly = false,
    runtime = {},
    subscribers = {},
    openUntil = {},
    authStopped = {},
    sharedQueries = {},
    responses = {},
    awaitingSources = {},
    datasources = {},
    templating = {},
    variableOptions = {},
    syncing = {},
    watches = {},
    isPast = {},
    secrets = secrets.new(),
    client = client.new(queue),
    turns = queue,
  }
end

-- A plugin setting that must be a number.
function M.setting(key: string, fallback: number): number
  local value = noctalia.getConfig(key)
  return if type(value) == "number" then value else fallback
end

function M.findConnection(app: App, id: string?): Connection?
  for _, connection in app.config.connections do
    if connection.id == id then
      return connection
    end
  end

  return nil
end

function M.runtimeOf(app: App, id: string): Runtime
  local known = app.runtime[id]

  if known then
    return known
  end

  local runtime: Runtime = { status = "idle", failures = 0, nextAt = 0, isFetching = false, isStale = false }
  app.runtime[id] = runtime

  return runtime
end

-- Fetches the card on the next tick, forgetting past failures.
function M.schedule(app: App, id: string)
  local runtime = M.runtimeOf(app, id)
  runtime.nextAt, runtime.failures = 0, 0
end

function M.takenIds(app: App): { [string]: boolean }
  local taken: { [string]: boolean } = {}

  for _, card in app.config.cards do
    taken[card.id] = true
  end

  for _, connection in app.config.connections do
    taken[connection.id] = true
  end

  return taken
end

function M.cardsUsing(app: App, connectionId: string): number
  local count = 0

  for _, card in app.config.cards do
    if card.connection == connectionId then
      count += 1
    end
  end

  return count
end

function M.publishStatus(app: App)
  local errors = 0

  for _, card in app.config.cards do
    local runtime = app.runtime[card.id]

    if runtime and runtime.status == "error" then
      errors += 1
    end
  end

  local status: types.Status = {
    cards = #app.config.cards,
    errors = errors,
    busy = client.busy(app.client),
    warning = app.warning,
    isOffline = noctalia.getSetting("shell.offline_mode") == true,
  }
  noctalia.state.set(keys.STATUS, status)
end

-- The configuration has no secrets, so the panel gets all of it.
function M.publishConfig(app: App)
  local connections = {}

  for _, connection in app.config.connections do
    local copy = util.deepCopy(connection)
    copy.authStopped = app.authStopped[connection.id]
    copy.usedBy = M.cardsUsing(app, connection.id)
    table.insert(connections, copy)
  end

  local config: types.PublishedConfig = {
    connections = connections,
    cards = app.config.cards,
    layout = app.config.layout,
    isReadOnly = app.isReadOnly,
    warning = app.warning,
    defaultBackend = secrets.defaultBackend(),
    rev = noctalia.nowMs(),
    startedAt = app.startedAt,
  }
  noctalia.state.set(keys.CONFIG, config)
  M.publishStatus(app)
end

function M.publishCard(app: App, id: string)
  local runtime = app.runtime[id]
  local state: types.CardState? = nil

  if runtime then
    state = {
      status = runtime.status,
      isLoading = runtime.isFetching,
      errorKind = runtime.errorKind,
      error = runtime.error,
      errorVar = runtime.errorVar,
      varOptions = runtime.varOptions,
      fetchedAt = runtime.fetchedAt,
      nextAt = if runtime.nextAt < math.huge then runtime.nextAt else nil,
      isStale = runtime.isStale,
      model = runtime.model,
    }
  end

  noctalia.state.set(`{keys.CARD_PREFIX}{id}`, state)
end

function M.publishLoading(app: App)
  local loading: { [string]: boolean } = {}

  for id, runtime in app.runtime do
    if runtime.isFetching then
      loading[id] = true
    end
  end

  noctalia.state.set(keys.LOADING, loading)
end

-- Is this panel on the screen, by its last heartbeat?
function M.isOpen(app: App, source: string): boolean
  return (app.openUntil[source] or 0) > noctalia.nowMs()
end

-- Stops asking a connection until the user looks at it, so that its account is not locked.
function M.pause(app: App, connectionId: string, kind: string)
  if app.authStopped[connectionId] == nil and M.findConnection(app, connectionId) then
    app.authStopped[connectionId] = kind
    M.publishConfig(app)
  end
end

-- Writes config.json and tells everyone. A failure stays visible as the panel's warning.
function M.save(app: App): boolean
  if app.isReadOnly then
    log.warn("configuration is read-only; nothing was saved")
    return false
  end

  local ok, err = store.save(app.config)
  app.warning = if ok then nil else `could not write config.json: {err}`

  if app.warning then
    log.error(app.warning)
  end

  M.publishConfig(app)

  return ok
end

return table.freeze(M)
