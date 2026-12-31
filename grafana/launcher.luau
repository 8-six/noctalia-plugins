--!strict
-- [[launcher_provider]] "gf": finds cards and shows their current value. A Grafana link imports it.

local alarm = require("./ui/alarm.luau")
local alertlib = require("./lib/alerts.luau")
local cardlib = require("./lib/card.luau")
local cmd = require("./lib/cmd.luau")
local headline = require("./ui/headline.luau")
local keys = require("./lib/keys.luau")
local text = require("./ui/text.luau")
local types = require("./lib/types.luau")

local BASE_SCORE, PREFIX_BONUS, IMPORT_SCORE, ALERT_SCORE, ACTION_SCORE = 50, 10, 100, 80, 20
local ORDER_WEIGHT = 0.01
local MAX_VALUES = 3
local DEFAULT_GLYPH = "chart-line"
local GLYPHS: { [string]: string? } = {
  barchart = "chart-bar",
  stat = "number-123",
  gauge = "gauge",
  bargauge = "align-left",
  piechart = "chart-donut",
  table = "table",
  text = "file-text",
}

local queue = cmd.new("launcher")

local function subtitle(card: types.Card): string
  local state: types.CardState? = noctalia.state.get(`{keys.CARD_PREFIX}{card.id}`)
  local values = headline.list(state, MAX_VALUES)
  local parts: { string } = {}

  for _, value in values do
    -- One value alone needs no name: the title says what it is.
    table.insert(parts, if #values > 1 then `{value.name}: {value.full}` else value.full)
  end

  local hidden = headline.count(state) - #values

  if hidden > 0 then
    table.insert(parts, noctalia.tr("card.more", { count = hidden }))
  end

  return if #parts > 0 then table.concat(parts, " · ") else card.source.dashboardTitle or ""
end

local function result(card: types.Card, position: number, wanted: string): LauncherResult?
  local title = cardlib.title(card)
  local searched = string.lower(`{title} {card.source.dashboardTitle or ""} {card.id}`)

  if not string.find(searched, wanted, 1, true) then
    return nil
  end

  local startsWith = wanted ~= "" and string.find(string.lower(title), wanted, 1, true) == 1

  return {
    id = `card:{card.id}`,
    title = title,
    subtitle = subtitle(card),
    glyph = GLYPHS[cardlib.kind(card)] or DEFAULT_GLYPH,
    score = BASE_SCORE - position * ORDER_WEIGHT + (if startsWith then PREFIX_BONUS else 0),
  }
end

-- Firing alerts stand before the cards.
local function alertResults(config: types.PublishedConfig, wanted: string): { LauncherResult }
  local alerts: types.Alerts? = noctalia.state.get(keys.ALERTS)
  local list: { LauncherResult } = {}

  for position, alert in if alerts then alerts.list else {} do
    local searched = string.lower(`{alert.name} {alert.subject or ""}`)

    if alert.state == "firing" and string.find(searched, wanted, 1, true) then
      local card = alertlib.cardOf(alert, config.cards)
      local state = if card then noctalia.state.get(`{keys.CARD_PREFIX}{card.id}`) else nil
      local parts = { alert.subject or alert.place, alarm.value(alert, state) or "", text.age(alert.since) }

      if parts[2] == "" then
        table.remove(parts, 2)
      end

      table.insert(list, {
        id = `alert:{alert.id}`,
        title = alert.name,
        subtitle = table.concat(parts, " · "),
        glyph = alarm.glyph(alert),
        score = ALERT_SCORE - position * ORDER_WEIGHT,
      })
    end
  end

  return list
end

local function actionResults(config: types.PublishedConfig, wanted: string): { LauncherResult }
  local list: { LauncherResult } = {}

  local function add(id: string, title: string, detail: string, glyph: string)
    if string.find(string.lower(title), wanted, 1, true) then
      table.insert(
        list,
        { id = id, title = title, subtitle = detail, glyph = glyph, score = ACTION_SCORE - #list * ORDER_WEIGHT }
      )
    end
  end

  if #config.cards > 0 then
    add("refresh", noctalia.tr("panel.refresh_all"), noctalia.trp("panel.cards", #config.cards), "refresh")
  end

  for _, connection in config.connections do
    add(`web:{connection.url}`, noctalia.tr("menu.open"), connection.name, "external-link")
  end

  return list
end

local function results(typed: string): { LauncherResult }
  local url = string.match(typed, "^%s*(https?://%S+)")

  if url then
    return {
      {
        id = `import:{url}`,
        title = noctalia.tr("launcher.import"),
        subtitle = url,
        glyph = "download",
        score = IMPORT_SCORE,
      },
    }
  end

  local config: types.PublishedConfig? = noctalia.state.get(keys.CONFIG)

  if config == nil then
    return {
      {
        id = "open",
        title = noctalia.tr("title"),
        subtitle = noctalia.tr("widget.starting"),
        glyph = DEFAULT_GLYPH,
      },
    }
  end

  local wanted = string.lower(typed)
  local list = alertResults(config, wanted)

  for position, id in config.layout.order do
    local card = cardlib.find(config.cards, id)
    local found = if card then result(card, position, wanted) else nil

    if found then
      table.insert(list, found)
    end
  end

  for _, action in actionResults(config, wanted) do
    table.insert(list, action)
  end

  if #list == 0 then
    local reason = noctalia.tr(if #config.cards == 0 then "widget.no_cards" else "launcher.none")
    table.insert(list, { id = "open", title = noctalia.tr("launcher.open"), subtitle = reason, glyph = DEFAULT_GLYPH })
  end

  return list
end

local function import(url: string)
  queue.send("card.import", { url = url }, text.notifyImport)
end

function onQuery(typed: string)
  launcher.setResults(typed, results(typed))
end

function onActivate(id: string)
  local url = string.match(id, "^import:(.+)$")

  if url then
    import(url)
    return
  end

  local page = string.match(id, "^web:(https?://.+)$")

  if page then
    noctalia.runAsync({ "xdg-open", page })
    return
  elseif id == "refresh" then
    queue.send("card.refresh", { id = "all" })
    return
  end

  local cardId, alertId = string.match(id, "^card:(.+)$"), string.match(id, "^alert:(.+)$")

  if cardId or alertId then
    noctalia.state.set(keys.FOCUS, { id = cardId, alert = alertId, t = noctalia.nowMs() })
  end

  noctalia.togglePanel(keys.PANEL_ID)
end
