--!strict
-- The Grafana API calls the service makes, each with its credentials and cache.

local apps = require("./app.luau")
local client = require("./client.luau")
local dashboard = require("../lib/dashboard.luau")
local query = require("../lib/query.luau")
local secrets = require("./secrets.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Connection = types.Connection
type Response = client.Response

export type Dashboard = { json: any, version: number?, slug: string?, folder: string? }

local DATASOURCES_TTL_MS = 10 * 60 * 1000
local asTable = util.asTable

local M = {}

function M.request(app: App, connection: Connection, options: client.Options, onResponse: client.OnResponse)
  secrets.get(app.secrets, connection, function(secret, err)
    if err then
      onResponse({ ok = false, status = 0, error = "secret_missing", message = err })
      return
    end

    client.request(app.client, connection, secret, options, onResponse)
  end)
end

local function readDatasources(settings: any): query.Datasources
  local known: query.Datasources = { byName = {}, byUid = {}, list = {} }

  for name, raw in asTable(settings.datasources) do
    local uid = util.asText(asTable(raw).uid)

    if uid == nil then
      continue
    end

    local source: query.Datasource = { uid = uid, type = util.asText(raw.type), name = util.asText(raw.name) or name }
    known.byName[source.name or uid] = source
    known.byUid[uid] = source

    if raw.isDefault then
      known.default = source
    end

    if asTable(raw.meta).builtIn ~= true then
      table.insert(known.list, source)
    end
  end

  known.default = known.default or known.byName[util.asText(settings.defaultDatasource) or ""]

  table.sort(known.list, function(a: query.Datasource, b: query.Datasource)
    local left: string, right: string = a.name or a.uid, b.name or b.uid
    return left < right
  end)

  return known
end

-- /api/frontend/settings works for any user; /api/datasources often needs an admin.
function M.datasources(app: App, connection: Connection, onLoaded: (query.Datasources?, Response?) -> ())
  local cached = app.datasources[connection.id]

  if cached and noctalia.nowMs() - cached.at < DATASOURCES_TTL_MS then
    onLoaded(cached.data, nil)
    return
  end

  local waiting = app.awaitingSources[connection.id]

  if waiting then
    table.insert(waiting, onLoaded)
    return
  end

  local callbacks = { onLoaded }
  app.awaitingSources[connection.id] = callbacks

  M.request(app, connection, { path = "/api/frontend/settings" }, function(response)
    app.awaitingSources[connection.id] = nil
    local known = if response.ok then readDatasources(asTable(response.data)) else nil

    if known then
      app.datasources[connection.id] = { at = noctalia.nowMs(), data = known }
    end

    -- Each card that waited builds its query now.
    for _, callback in callbacks do
      turns.add(app.turns, function()
        callback(known, if known then nil else response)
      end, function(message)
        callback(nil, { ok = false, status = 0, error = "internal", message = message })
      end)
    end
  end)
end

local function unreadable(response: Response, kind: string): Response
  return { ok = false, status = response.status, error = kind }
end

function M.dashboard(app: App, connection: Connection, uid: string, onLoaded: (Dashboard?, Response?) -> ())
  M.request(app, connection, { path = `/api/dashboards/uid/{util.encodeUrl(uid)}` }, function(response)
    if not response.ok then
      onLoaded(nil, response)
      return
    end

    local json, meta = asTable(response.data).dashboard, asTable(asTable(response.data).meta)

    if type(json) ~= "table" then
      onLoaded(nil, unreadable(response, "bad_json"))
    elseif json.panels == nil and json.elements ~= nil then
      onLoaded(nil, unreadable(response, "dashboard_v2"))
    else
      app.templating[`{connection.id}/{uid}`] = { at = noctalia.nowMs(), data = { templating = json.templating } }
      onLoaded({
        json = json,
        version = tonumber(json.version) or tonumber(meta.version),
        slug = util.asText(meta.slug),
        folder = util.asText(meta.folderTitle),
      }, nil)
    end
  end)
end

-- A library panel has only a reference in the dashboard: fetch its model and merge it.
function M.panel(app: App, connection: Connection, panelJson: any, onLoaded: (any?, Response?) -> ())
  local uid = util.asText(asTable(panelJson.libraryPanel).uid)

  if uid == nil or panelJson.targets ~= nil then
    onLoaded(panelJson, nil)
    return
  end

  M.request(app, connection, { path = `/api/library-elements/{util.encodeUrl(uid)}` }, function(response)
    local model = asTable(asTable(response.data).result).model

    if response.ok and type(model) == "table" then
      onLoaded(dashboard.mergeLibrary(panelJson, model), nil)
    else
      onLoaded(nil, if response.ok then unreadable(response, "bad_json") else response)
    end
  end)
end

return table.freeze(M)
