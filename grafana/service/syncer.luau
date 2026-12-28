--!strict
-- Checks imported panels against Grafana. By card: apply the change (auto), ask first (warn) or
-- never look (off).

local apps = require("./app.luau")
local cards = require("../lib/card.luau")
local dashboard = require("../lib/dashboard.luau")
local grafana = require("./grafana.luau")
local sync = require("../lib/sync.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Card = types.Card
type OnSynced = (changed: number, err: string?) -> ()

local DEFAULT_CHECK_HOURS = 6
local HOUR_SECONDS = 3600
local REREAD_SECONDS = 60

local M = {}

-- Replaces what the card follows and keeps the previous version for "Undo".
function M.apply(app: App, card: Card, new: types.Upstream, version: number?)
  local source = card.source
  local old = source.upstream
  cards.rememberTitle(card, old.spec.title, new.spec.title)
  source.previous = { upstream = old, version = source.version }
  source.upstream, source.version, source.pending = new, version, nil
  source.notice = { kind = "updated", at = os.time(), version = version, changes = sync.changes(old, new) }
  apps.schedule(app, card.id)
end

local function cardsOf(app: App, connectionId: string, uid: string): { Card }
  local found: { Card } = {}

  for _, card in app.config.cards do
    if card.connection == connectionId and cards.isImport(card) and card.source.uid == uid then
      table.insert(found, card)
    end
  end

  return found
end

local function markFailure(app: App, targets: { Card }, kind: string?)
  for _, card in targets do
    card.source.checkedAt = os.time()

    if kind == "notfound" then
      card.source.notice = { kind = "dashboard_gone", at = os.time() }
    end
  end

  apps.save(app)
end

-- The panel is the same, but this version of the plugin reads more of it: replace it quietly.
local function readAgain(app: App, card: Card, new: types.Upstream?, version: number?): boolean
  local source = card.source

  if new == nil or source.upstream.shape == sync.SHAPE or version == nil or version ~= source.version then
    return false
  end

  source.upstream = new
  apps.schedule(app, card.id)

  return true
end

local function propose(source: types.Source, new: types.Upstream?, version: number?, reason: string?)
  source.pending = if new then { upstream = new, version = version, reason = reason } else nil
  source.notice = {
    kind = if reason then "not_reproducible" else "pending",
    reason = reason,
    at = os.time(),
    version = version,
    changes = if new then sync.changes(source.upstream, new) else {},
  }
end

-- Compares one card with its panel as it is now. Returns true when the card changed.
local function compare(app: App, card: Card, new: types.Upstream?, version: number?, isForced: boolean): boolean
  local source = card.source

  if new and util.deepEqual(new, source.upstream) then
    source.version = version
    return false
  end

  -- You undid this version: wait for the next one.
  if version ~= nil and source.ignoredVersion == version then
    return false
  end

  local mode = card.sync or "auto"
  local reason = sync.blocker(source.upstream, new)

  if new and reason == nil and mode == "auto" then
    M.apply(app, card, new, version)
    return true
  end

  if mode ~= "off" or isForced then
    propose(source, new, version, reason)
  end

  return false
end

local function syncCard(
  app: App,
  connection: types.Connection,
  card: Card,
  loaded: grafana.Dashboard,
  isForced: boolean,
  onDone: (changed: boolean) -> ()
)
  local source = card.source
  source.checkedAt = os.time()
  source.dashboardTitle = util.asText(loaded.json.title) or source.dashboardTitle
  local isCurrent = source.version == loaded.version and source.upstream.shape == sync.SHAPE
  local isSkipped = card.sync == "off" or isCurrent

  if isSkipped and not isForced then
    onDone(false)
    return
  end

  local panel = dashboard.findPanel(loaded.json, source.panelId or -1)

  if panel == nil then
    onDone(compare(app, card, nil, loaded.version, isForced))
    return
  end

  grafana.panel(app, connection, panel, function(merged)
    local new = if merged then sync.upstream(loaded.json, merged, source.urlVars) else nil
    onDone(readAgain(app, card, new, loaded.version) or compare(app, card, new, loaded.version, isForced))
  end)
end

function M.dashboard(app: App, connectionId: string, uid: string, isForced: boolean, onSynced: OnSynced?)
  local report: OnSynced = onSynced or function() end
  local connection = apps.findConnection(app, connectionId)
  local key = `{connectionId}/{uid}`

  if connection == nil or app.syncing[key] then
    report(0, if connection then "busy" else "no_connection")
    return
  end

  app.syncing[key] = true

  grafana.dashboard(app, connection, uid, function(loaded, failure)
    app.syncing[key] = nil
    local targets = cardsOf(app, connectionId, uid)

    if loaded == nil then
      local kind = if failure then failure.error else nil
      markFailure(app, targets, kind)
      report(0, kind or "unknown")

      return
    end

    local remaining, changed = #targets, 0

    local function onCard(didChange: boolean)
      remaining -= 1
      changed += if didChange then 1 else 0

      if remaining == 0 then
        apps.save(app)
        report(changed, nil)
      end
    end

    for _, card in targets do
      turns.add(app.turns, function()
        syncCard(app, connection, card, loaded, isForced, onCard)
      end, function()
        onCard(false)
      end)
    end
  end)
end

-- Every dashboard once. Without `isForced`, only the ones whose last check is old enough.
function M.all(app: App, isForced: boolean)
  local maxAge = apps.setting("sync_check_hours", DEFAULT_CHECK_HOURS) * HOUR_SECONDS
  local seen: { [string]: boolean } = {}

  for _, card in app.config.cards do
    local uid = card.source.uid
    local isWatched = cards.isImport(card) and (isForced or card.sync ~= "off")
    local isOld = card.source.upstream.shape ~= sync.SHAPE
    local wait = if isOld then math.min(maxAge, REREAD_SECONDS) else maxAge
    local isDue = isForced or os.time() - (card.source.checkedAt or 0) >= wait
    local key = `{card.connection}/{uid}`

    if uid and isWatched and isDue and not seen[key] and not app.authStopped[card.connection] then
      seen[key] = true
      M.dashboard(app, card.connection, uid, isForced)
    end
  end
end

return table.freeze(M)
