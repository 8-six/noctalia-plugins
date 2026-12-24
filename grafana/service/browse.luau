--!strict
-- Lists for the "Add card" screen: dashboards, their panels and the data sources.

local apps = require("./app.luau")
local client = require("./client.luau")
local dashboard = require("../lib/dashboard.luau")
local grafana = require("./grafana.luau")
local types = require("../lib/types.luau")
local urlparse = require("../lib/urlparse.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Handler = (app: App, connection: types.Connection, args: any, reply: types.ReplyFn) -> ()

local SEARCH_LIMIT = 60

local M = {}

local function withConnection(handler: Handler): (App, any, types.ReplyFn) -> ()
  return function(app, args, reply)
    local connection = apps.findConnection(app, args.connection)

    if connection then
      handler(app, connection, args, reply)
    else
      reply({ ok = false, error = "no_connection" })
    end
  end
end

M.dashboards = withConnection(function(app, connection, args, reply)
  local text = util.encodeUrl(tostring(args.query or ""))
  local path = `/api/search?type=dash-db&limit={SEARCH_LIMIT}&query={text}`

  grafana.request(app, connection, { path = path }, function(response)
    if not response.ok then
      reply(client.failureReply(response))
      return
    end

    local list = {}

    for _, entry in util.asTable(response.data) do
      local uid = util.asText(util.asTable(entry).uid)

      if uid then
        table.insert(list, { uid = uid, title = util.asText(entry.title) or uid, folder = entry.folderTitle })
      end
    end

    reply({ ok = true, dashboards = list })
  end)
end)

M.panels = withConnection(function(app, connection, args, reply)
  local uid = tostring(args.uid)

  grafana.dashboard(app, connection, uid, function(loaded, failure)
    if loaded == nil then
      reply(client.failureReply(failure))
      return
    end

    reply({
      ok = true,
      uid = uid,
      dashboardTitle = loaded.json.title,
      url = urlparse.build({ base = connection.url, uid = uid, slug = loaded.slug }),
      panels = dashboard.panelList(loaded.json),
    })
  end)
end)

M.datasources = withConnection(function(app, connection, _args, reply)
  grafana.datasources(app, connection, function(known, failure)
    if known then
      reply({ ok = true, datasources = known.list })
    else
      reply(client.failureReply(failure))
    end
  end)
end)

return table.freeze(M)
