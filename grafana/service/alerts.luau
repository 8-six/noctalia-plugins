--!strict
-- Reads the alert rules of every connection once a minute, tells what began and ended, and publishes the rest.

local alertlib = require("../lib/alerts.luau")
local apps = require("./app.luau")
local client = require("./client.luau")
local grafana = require("./grafana.luau")
local keys = require("../lib/keys.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Alert = types.Alert
type Watch = apps.Watch

local PATH = `/api/prometheus/grafana/api/v1/rules?limit_alerts={alertlib.MOST_INSTANCES}`
local EVERY_MS, MOST_RETRY_MS = 60000, 900000
local REFUSED_RETRY_MS = 1800000
-- The account may not see the rules, or this Grafana has none. Its cards still work.
local REFUSALS: { [string]: boolean? } = { forbidden = true, notfound = true }
local MOST_NOTICES = 2 -- at once, before they become one

local M = {}

local function newWatch(): Watch
  return { nextAt = 0, failures = 0, isFetching = false, hasRead = false, firing = {}, list = {}, normal = 0 }
end

local function publish(app: App)
  local alerts: types.Alerts = { list = {}, normal = 0, problems = {} }

  for id, watch in app.watches do
    table.move(watch.list, 1, #watch.list, #alerts.list + 1, alerts.list)
    alerts.normal += watch.normal

    if watch.problem then
      alerts.problems[id] = watch.problem
    end
  end

  alertlib.sort(alerts.list)

  -- Whoever draws them would draw again.
  if not util.deepEqual(noctalia.state.get(keys.ALERTS), alerts) then
    noctalia.state.set(keys.ALERTS, alerts)
  end
end

local function notify(alert: Alert, hasBegun: boolean)
  local title = noctalia.tr(if hasBegun then "alerts.began" else "alerts.ended", { name = alert.name })
  local details: { string } = {}

  for _, detail in { alert.subject or alert.place, if hasBegun then alert.summary or "" else "" } do
    if detail ~= "" then
      table.insert(details, detail)
    end
  end

  local options: NotifyOptions = {
    actions = { { id = "default", label = noctalia.tr("alerts.see") } },
    onAction = "onAlert",
    context = alert.id,
  }
  local send = if hasBegun and not alert.isMild then noctalia.notifyError else noctalia.notify
  send(title, table.concat(details, "\n"), options)
end

local function notifyAll(list: { Alert }, hasBegun: boolean)
  if #list > MOST_NOTICES then
    noctalia.notify(
      noctalia.tr("title"),
      noctalia.trp(if hasBegun then "alerts.began_many" else "alerts.ended_many", #list)
    )
    return
  end

  for _, alert in list do
    notify(alert, hasBegun)
  end
end

-- What already fired when the service started is in the bar, and is not news.
local function tell(watch: Watch, list: { Alert })
  local began, ended = alertlib.changes(watch.firing, list)

  if watch.hasRead and noctalia.getConfig("alerts") == "notify" then
    notifyAll(began, true)
    notifyAll(ended, false)
  end

  table.clear(watch.firing)

  for _, alert in list do
    if alert.state == "firing" then
      watch.firing[alert.id] = alert
    end
  end
end

-- The last reading stays: not hearing from Grafana does not mean that an alert ended.
local function fail(app: App, connectionId: string, watch: Watch, kind: string)
  watch.failures += 1
  watch.problem = kind
  watch.nextAt = noctalia.nowMs()
    + (if REFUSALS[kind] then REFUSED_RETRY_MS else math.min(EVERY_MS * 2 ^ (watch.failures - 1), MOST_RETRY_MS))

  if kind == "auth" or kind == "secret_missing" then
    apps.pause(app, connectionId, kind)
  end
end

local function receive(app: App, connectionId: string, watch: Watch, response: client.Response)
  watch.isFetching = false

  -- The connection was deleted or changed in the meantime.
  if app.watches[connectionId] ~= watch then
    return
  end

  local list, normal = nil :: { Alert }?, 0

  if response.ok then
    list, normal = alertlib.parse(connectionId, response.data)
  end

  if list then
    tell(watch, list)
    watch.list, watch.normal, watch.problem = list, normal, nil
    watch.hasRead, watch.failures = true, 0
    watch.nextAt = noctalia.nowMs() + EVERY_MS
  else
    fail(app, connectionId, watch, response.error or "bad_json")
  end

  publish(app)
end

local function forget(app: App)
  if next(app.watches) then
    table.clear(app.watches)
    publish(app)
  end
end

function M.tick(app: App)
  if noctalia.getConfig("alerts") == "off" then
    forget(app)
    return
  end

  local now = noctalia.nowMs()

  for id in app.watches do
    if apps.findConnection(app, id) == nil then
      app.watches[id] = nil
      publish(app)
    end
  end

  for _, connection in app.config.connections do
    local watch = app.watches[connection.id] or newWatch()
    app.watches[connection.id] = watch

    if not watch.isFetching and now >= watch.nextAt and app.authStopped[connection.id] == nil then
      watch.isFetching = true
      grafana.request(app, connection, { path = PATH }, function(response)
        receive(app, connection.id, watch, response)
      end)
    end
  end
end

-- Reads all of them again `delayMs` from now.
function M.refresh(app: App, delayMs: number)
  for _, watch in app.watches do
    watch.failures, watch.nextAt = 0, noctalia.nowMs() + delayMs
  end
end

return table.freeze(M)
