--!strict
-- [[service]] The only entry that talks to Grafana and writes to disk. It keeps config.json, fetches
-- cards while something shows them, and answers the other entries through noctalia.state.

local alerts = require("./service/alerts.luau")
local apps = require("./service/app.luau")
local cache = require("./service/cache.luau")
local cardlib = require("./lib/card.luau")
local commands = require("./service/commands.luau")
local fetcher = require("./service/fetcher.luau")
local importer = require("./service/importer.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local migrate = require("./service/migrate.luau")
local store = require("./service/store.luau")
local syncer = require("./service/syncer.luau")
local text = require("./ui/text.luau")
local turns = require("./shared/turns.luau")

local VERSION = "3.1.0"
local TICK_MS = 1000
local SYNC_SCAN_MS = 60000

-- The settings the service itself uses. The others are about looks, and need no new data.
local OWN_SETTINGS = table.freeze({ "min_refresh_seconds", "cache_max_mb", "sync_check_hours" })

local app = apps.new(VERSION, turns.new(TICK_MS))
local lastTick = 0
local lastSyncScan = 0
local lastSettings = ""

local function load(reason: string)
  local loaded = store.load()
  app.config, app.warning, app.isReadOnly = loaded.config, loaded.warning, loaded.isReadOnly

  if loaded.warning then
    log.warn(loaded.warning)
  end

  for id in app.runtime do
    if cardlib.find(app.config.cards, id) == nil then
      app.runtime[id] = nil
      apps.publishCard(app, id)
    end
  end

  for _, card in app.config.cards do
    apps.schedule(app, card.id)
    apps.publishCard(app, card.id)
  end

  log.info(`configuration loaded ({reason}): {#app.config.connections} connections, {#app.config.cards} cards`)
  apps.publishLoading(app)
  apps.publishConfig(app)
end

local function ownSettings(): string
  local values: { string } = {}

  for i, key in OWN_SETTINGS do
    values[i] = tostring(noctalia.getConfig(key))
  end

  return table.concat(values, ":")
end

local function logStatus()
  local lines = {}

  for _, id in app.config.layout.order do
    local runtime = apps.runtimeOf(app, id)
    table.insert(lines, `{id}={runtime.status}{if runtime.errorKind then `/{runtime.errorKind}` else ""}`)
  end

  log.info(`status: {table.concat(lines, " ")}`)
end

-- noctalia msg plugin 8-six/grafana:service all ping | reload | refresh [id] | sync | status
-- noctalia msg plugin 8-six/grafana:service all import <link>
local IPC: { [string]: ((payload: string) -> ())? } = {
  ping = function()
    local counts = { version = VERSION, connections = #app.config.connections, cards = #app.config.cards }
    noctalia.notify(noctalia.tr("title"), noctalia.tr("ipc.pong", counts))
  end,
  reload = function()
    load("ipc")
    noctalia.notify(noctalia.tr("title"), noctalia.tr("ipc.reloaded"))
  end,
  refresh = function(payload)
    fetcher.refresh(app, payload)
  end,
  sync = function()
    syncer.all(app, true)
  end,
  import = function(payload)
    importer.fromLink(app, { url = payload }, text.notifyImport)
  end,
  status = logStatus,
}

function update()
  local now = noctalia.nowMs()

  -- The updates in between are quick ones, for the turns.
  if turns.run(app.turns) and now - lastTick < TICK_MS then
    return
  end

  lastTick = now
  fetcher.tick(app)
  alerts.tick(app)

  if now - lastSyncScan > SYNC_SCAN_MS then
    lastSyncScan = now
    syncer.all(app, false)
  end
end

-- A click on the notification of an alert.
function onAlert(_action: string, context: any)
  noctalia.state.set(keys.FOCUS, { alert = tostring(context or ""), t = noctalia.nowMs() })

  -- An open panel hears the state, and would close here.
  if not apps.isOpen(app, "panel") and not apps.isOpen(app, "expanded") then
    noctalia.togglePanel(keys.PANEL_ID)
  end
end

function onResume()
  fetcher.resume(app)
end

function onConfigChanged()
  local settings = ownSettings()

  if settings == lastSettings then
    return
  end

  lastSettings = settings

  for _, card in app.config.cards do
    apps.schedule(app, card.id)
  end

  cache.trim(app)
end

function onIpc(event: string, payload: any)
  local handler = IPC[event]

  if handler then
    handler(tostring(payload or ""))
  else
    log.warn(`unknown IPC event: {event}`)
  end
end

local function listen()
  for _, source in keys.CMD_SOURCES do
    commands.listen(app, source)
  end

  noctalia.state.watch(keys.HEARTBEAT, function(value)
    if fetcher.heartbeat(app, value) then
      syncer.all(app, false)
    end
  end)
end

local function start()
  if migrate.run() then
    log.info("brought connections and cards from 8-six/noctalia-grafana")
  end

  -- First, because the widgets answer at once to what this publishes.
  listen()
  lastSettings = ownSettings()
  load("start")
  cache.load(app)
  cache.trim(app)
  turns.rest(app.turns, TICK_MS)
end

start()
