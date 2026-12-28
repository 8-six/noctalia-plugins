--!strict
-- New cards: from a Grafana link, or from a query typed in the panel.

local apps = require("./app.luau")
local client = require("./client.luau")
local dashboard = require("../lib/dashboard.luau")
local grafana = require("./grafana.luau")
local query = require("../lib/query.luau")
local sync = require("../lib/sync.luau")
local turns = require("../shared/turns.luau")
local types = require("../lib/types.luau")
local urlparse = require("../lib/urlparse.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Card = types.Card

type Problem = { panel: number, reason: string }

type Import = {
  app: App,
  connection: types.Connection,
  link: urlparse.Link,
  url: string,
  loaded: grafana.Dashboard,
  range: types.Range?,
}

local WIDE_TYPES: { [string]: boolean } = { timeseries = true, barchart = true, table = true }

local MAX_TITLE = 48 -- of a card named after its query

local M = {}

-- Puts the card at the end of the grid. The caller saves.
function M.add(app: App, card: Card)
  table.insert(app.config.cards, card)
  table.insert(app.config.layout.order, card.id)
  apps.schedule(app, card.id)
end

local function connectionFor(app: App, base: string): types.Connection?
  local wanted = urlparse.normalizeBase(base)

  for _, connection in app.config.connections do
    if urlparse.normalizeBase(connection.url) == wanted then
      return connection
    end
  end

  return nil
end

local function defaultSpan(kind: string): number
  return if WIDE_TYPES[kind] then 2 else 1
end

local function buildCard(import: Import, panelId: number, panelJson: any): Card
  local link, loaded = import.link, import.loaded
  local upstream = sync.upstream(loaded.json, panelJson, link.vars)
  upstream.refresh = link.refresh or upstream.refresh

  return {
    id = util.newId("c-", apps.takenIds(import.app)),
    connection = import.connection.id,
    source = {
      kind = "import",
      url = import.url,
      base = link.base,
      uid = link.uid,
      slug = loaded.slug or link.slug,
      panelId = panelId,
      dashboardTitle = util.asText(loaded.json.title),
      folder = loaded.folder,
      version = loaded.version,
      urlVars = link.vars,
      upstream = upstream,
      checkedAt = os.time(),
      importedAt = os.time(),
    },
    sync = "auto",
    range = import.range,
    span = defaultSpan(upstream.spec.type),
    height = "md",
    colors = "theme",
  }
end

-- Imports the panels one by one, so the cards keep the order of the list. Each has a turn of its own.
local function importPanels(import: Import, ids: { number }, isRelative: boolean, reply: types.ReplyFn)
  local created: { string } = {}
  local problems: { Problem } = {}
  local step: (index: number) -> ()

  local function continueFrom(index: number)
    turns.add(import.app.turns, function()
      step(index)
    end, function()
      table.insert(problems, { panel = ids[index], reason = "internal" })
      continueFrom(index + 1)
    end)
  end

  function step(index: number)
    local id = ids[index]

    if id == nil then
      if #created > 0 then
        apps.save(import.app)
      end

      reply({
        ok = #created > 0,
        cards = created,
        problems = problems,
        relativized = isRelative,
        error = if #created == 0 then "panel_not_found" else nil,
      })

      return
    end

    local panel = dashboard.findPanel(import.loaded.json, id)

    if panel == nil then
      table.insert(problems, { panel = id, reason = "panel_not_found" })
      continueFrom(index + 1)

      return
    end

    grafana.panel(import.app, import.connection, panel, function(merged, failure)
      if merged then
        local card = buildCard(import, id, merged)
        M.add(import.app, card)
        table.insert(created, card.id)
      else
        table.insert(problems, { panel = id, reason = if failure then failure.error or "library" else "library" })
      end

      continueFrom(index + 1)
    end)
  end

  continueFrom(1)
end

-- args: { url, connection?, panels? }. A link without a panel answers with the list to choose from.
function M.fromLink(app: App, args: any, reply: types.ReplyFn)
  local url = tostring(args.url or "")
  local link, err = urlparse.parse(url)

  if link == nil then
    reply({ ok = false, error = err })
    return
  end

  local connection = if args.connection
    then apps.findConnection(app, args.connection)
    else connectionFor(app, link.base)

  if connection == nil then
    reply({ ok = false, error = "need_connection", base = link.base })
    return
  end

  grafana.dashboard(app, connection, link.uid, function(loaded, failure)
    if loaded == nil then
      reply(client.failureReply(failure))
      return
    end

    local ids: { number } = util.asTable(args.panels)

    if #ids == 0 and link.panelId then
      ids = { link.panelId }
    end

    if #ids == 0 then
      reply({
        ok = true,
        choose = true,
        uid = link.uid,
        dashboardTitle = loaded.json.title,
        panels = dashboard.panelList(loaded.json),
        connection = connection.id,
      })
      return
    end

    local range, isRelative = sync.relativize(link.from, link.to, noctalia.nowMs())
    local import: Import = {
      app = app,
      connection = connection,
      link = link,
      url = url,
      loaded = loaded,
      range = if range.from then range else nil,
    }
    importPanels(import, ids, isRelative, reply)
  end)
end

-- A card built from form fields: { connection, title, type, datasource, query, unit, refresh, from }.
function M.fromQuery(app: App, args: any): (Card?, string?)
  local connection = apps.findConnection(app, args.connection)

  if connection == nil then
    return nil, "no_connection"
  end

  local kind = dashboard.chartKind(tostring(args.type))
  local target = query.targetFromText(args.query, kind)

  if target == nil then
    return nil, "bad_query"
  end

  local spec: types.Spec = {
    panelId = 0,
    type = kind,
    rawType = kind,
    supported = true,
    title = util.asText(args.title) or util.shorten(util.trim(tostring(args.query)), MAX_TITLE),
    datasource = args.datasource,
    targets = { target },
    unit = util.asText(args.unit),
    transformations = 0,
    overrides = {},
    areRows = true, -- "select status, count(*)" means one value per status
    isStacked = args.isStacked,
  }

  return {
    id = util.newId("c-", apps.takenIds(app)),
    connection = connection.id,
    source = { kind = "query", upstream = { spec = spec, vars = {} } },
    sync = "off",
    range = { from = util.asText(args.from) or "now-6h", to = "now" },
    refresh = util.asText(args.refresh),
    span = defaultSpan(kind),
    height = "md",
    colors = "theme",
  },
    nil
end

function M.create(app: App, args: any, reply: types.ReplyFn)
  local card, err = M.fromQuery(app, args)

  if card == nil then
    reply({ ok = false, error = err })
    return
  end

  M.add(app, card)
  apps.save(app)
  reply({ ok = true, cards = { card.id } })
end

return table.freeze(M)
