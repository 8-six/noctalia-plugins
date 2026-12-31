--!strict
-- The alerts of Grafana: a line above the cards, and a page with the list, one of them in full and its card.

local alarm = require("../ui/alarm.luau")
local alertlib = require("../lib/alerts.luau")
local cardView = require("./card.luau")
local context = require("./context.luau")
local headline = require("../ui/headline.luau")
local keys = require("../lib/keys.luau")
local kit = require("../ui/kit.luau")
local lit = require("../shared/lit.luau")
local palette = require("../ui/palette.luau")
local plot = require("../ui/plot.luau")
local style = require("../ui/style.luau")
local summary = require("./summary.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Alert = types.Alert
type Card = types.Card

local SPACE, TYPE = style.SPACE, style.TYPE
local PILL, PILL_FILL, PILL_LIT, PILL_BORDER = 30, 0.14, 0.26, 0.5
local PILL_CHROME = 2 * SPACE.md + style.GLYPH.sm + SPACE.sm -- the padding, the glyph and its gap
local LIST_WIDTH, LIST_PART = 300, 0.34
local HEADING, ENTRY = 20, 52
local CARD_HEIGHT, SERIES_HEIGHT = 260, 190
local FACT_WIDTH = 90
local OPEN_WIDTH = 170 -- what the name of the alert leaves for the button

local M = {}

local function listOf(self: Panel): { Alert }
  return if self.alerts then self.alerts.list else {}
end

function M.firing(self: Panel): number
  return alertlib.count(self.alerts, "firing")
end

-- Opens the page at an alert, or at the first one.
function M.open(self: Panel, alert: Alert?)
  local id = if alert then alert.id else nil

  if self.source == "compact" then
    noctalia.state.set(keys.FOCUS, { alert = id or "", t = noctalia.nowMs() })
    noctalia.togglePanel(keys.PANEL_ID)
    return
  end

  self.alertId = id
  context.go(self, "alerts")
end

local function valueOf(self: Panel, alert: Alert): string?
  local card = if self.config then alertlib.cardOf(alert, self.config.cards) else nil
  return if card then alarm.value(alert, self.states[card.id]) else nil
end

-- What is not nil, with a dot in between.
local function joined(first: string?, second: string?): string
  return if first and second then `{first} · {second}` else first or second or ""
end

local function pill(self: Panel, alert: Alert, detail: string): UiNode
  local color = alarm.color(alert)
  local children = {
    ui.glyph({ name = alarm.glyph(alert), size = style.GLYPH.sm, color = color }),
    ui.label({ text = alert.name, fontSize = TYPE.dense, fontWeight = "medium", maxLines = 1 }),
  }

  if detail ~= "" then
    table.insert(
      children,
      ui.label({ text = detail, fontSize = TYPE.dense, color = "on_surface_variant", maxLines = 1 })
    )
  end

  local node = ui.row({
    key = `pill:{alert.id}`,
    height = style.text(PILL),
    paddingH = SPACE.md,
    gap = SPACE.sm,
    align = "center",
    radius = style.round(style.text(PILL)),
    fill = palette.alpha(color, PILL_FILL),
    border = palette.alpha(color, PILL_BORDER),
    borderWidth = style.LINE,
    tooltip = alert.summary,
    onClick = function()
      M.open(self, alert)
    end,
  }, children)

  return lit.on(`pill:{alert.id}`, node, { fill = palette.alpha(color, PILL_LIT) })
end

local function seeAll(self: Panel, label: string): UiNode
  return ui.button({
    key = "all",
    text = label,
    variant = "ghost",
    controlSize = "sm",
    fontSize = TYPE.dense,
    onClick = function()
      M.open(self)
    end,
  })
end

function M.pillsHeight(self: Panel): number
  return if M.firing(self) > 0 then math.max(style.text(PILL), style.CONTROL.sm) else 0
end

-- One line, with as many as fit. The first always shows: a long name is cut by the edge.
function M.pills(self: Panel, width: number): UiNode
  local isCompact = self.source == "compact"
  local count = M.firing(self)
  local all = noctalia.tr("alerts.see_all")
  local rest = `+{count}`
  local taken = plot.textWidth(if isCompact then rest else `{all} ({count})`, TYPE.dense) + 2 * SPACE.xl
  local nodes: { UiNode } = {}

  for i = 1, count do
    local alert = listOf(self)[i]
    local detail = if isCompact then "" else joined(valueOf(self, alert), text.since(alert.since))
    local words = plot.textWidth(alert.name, TYPE.dense)
      + (if detail ~= "" then SPACE.sm + plot.textWidth(detail, TYPE.dense) else 0)
    taken += words + PILL_CHROME + SPACE.sm

    if i > 1 and taken > width then
      break
    end

    table.insert(nodes, pill(self, alert, detail))
  end

  local hidden = count - #nodes

  if not isCompact then
    table.insert(nodes, ui.spacer({ key = "gap", flexGrow = 1 }))
    table.insert(nodes, seeAll(self, if hidden > 0 then `{all} ({count})` else all))
  elseif hidden > 0 then
    table.insert(nodes, seeAll(self, `+{hidden}`))
  end

  return ui.row(
    { key = "pills", width = width, height = M.pillsHeight(self), gap = SPACE.sm, align = "center", clip = true },
    nodes
  )
end

-- For the header of the home screen.
function M.bell(self: Panel): UiNode?
  local alerts, count = self.alerts, M.firing(self)

  if alerts == nil or count == 0 then
    return nil
  end

  local node = ui.row({
    key = "alerts",
    height = style.CONTROL.sm,
    paddingH = SPACE.sm,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    tooltip = noctalia.trp("alerts.firing_count", count),
    onClick = function()
      M.open(self)
    end,
  }, { alarm.bell(tostring(count), alarm.worst(alerts), TYPE.dense) })

  return lit.on("alerts", node)
end

-- One line about all of them, for the options.
function M.status(self: Panel): string
  local alerts = self.alerts

  if noctalia.getConfig("alerts") == "off" then
    return noctalia.tr("alerts.off")
  elseif alerts == nil then
    return ""
  end

  for id, kind in alerts.problems do
    local connection = context.findConnection(self, id)
    return `{if connection then connection.name else id}: {text.errorTitle(kind)}`
  end

  return joined(noctalia.trp("alerts.firing_count", M.firing(self)), noctalia.trp("alerts.normal_count", alerts.normal))
end

local function heading(label: string, count: number, color: string): UiNode
  return ui.row({ key = label, height = style.text(HEADING), gap = SPACE.sm, align = "center" }, {
    ui.label({ text = noctalia.tr(label), fontSize = TYPE.caption, fontWeight = "semibold" }),
    ui.label({ text = tostring(count), fontSize = TYPE.caption, fontWeight = "bold", color = color }),
  })
end

local function entry(self: Panel, alert: Alert, isChosen: boolean, width: number): UiNode
  local color = alarm.color(alert)
  local value = valueOf(self, alert)
  local taken = 2 * SPACE.md + style.GLYPH.sm + SPACE.md
  local valueWidth = if value then plot.textWidth(value, TYPE.caption) + 2 * SPACE.md else 0
  local room = width - taken - valueWidth
  local children = {
    ui.glyph({ name = alarm.glyph(alert), size = style.GLYPH.sm, color = color }),
    ui.column({ key = "words", width = room, align = "start" }, {
      ui.label({ text = alert.name, fontSize = TYPE.caption, fontWeight = "semibold", maxLines = 1, maxWidth = room }),
      ui.label({
        text = joined(alert.subject, text.age(alert.since)),
        fontSize = TYPE.dense,
        color = "on_surface_variant",
        maxLines = 1,
        maxWidth = room,
      }),
    }),
  }

  if value then
    table.insert(children, ui.spacer({ key = "gap", flexGrow = 1 }))
    table.insert(
      children,
      ui.label({ text = value, fontSize = TYPE.caption, fontWeight = "semibold", color = color, maxLines = 1 })
    )
  end

  local node = ui.row({
    key = `alert:{alert.id}`,
    width = width,
    height = style.text(ENTRY),
    paddingH = SPACE.md,
    gap = SPACE.md,
    align = "center",
    radius = style.radius(style.RADIUS.lg),
    fill = if isChosen then "primary/0.14" else nil,
    border = if isChosen then "primary/0.6" else nil,
    borderWidth = style.LINE,
    onClick = function()
      self.alertId = alert.id
      context.invalidate(self)
    end,
  }, children)

  return if isChosen then node else lit.on(`alert:{alert.id}`, node)
end

local function problemsOf(self: Panel, alerts: types.Alerts): { UiNode }
  local nodes: { UiNode } = {}

  for _, connection in if self.config then self.config.connections else {} do
    local kind = alerts.problems[connection.id]

    if kind then
      table.insert(
        nodes,
        ui.label({
          key = `problem:{connection.id}`,
          text = `{connection.name}: {text.errorTitle(kind)}`,
          fontSize = TYPE.dense,
          color = palette.warning(),
          maxLines = 1,
        })
      )
    end
  end

  return nodes
end

local function outlined(self: Panel, node: UiNode): UiNode
  node.props.border = if style.hasCardBorders() then self.outline.color else nil
  node.props.borderWidth = self.outline.width

  return node
end

local function frame(key: string, width: number, children: { UiNode }): UiNode
  return ui.column({
    key = key,
    width = width,
    gap = SPACE.md,
    padding = SPACE.lg,
    align = "start",
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
  }, children)
end

-- The list, and how tall it is.
local function entries(self: Panel, alerts: types.Alerts, chosen: Alert?, width: number): ({ UiNode }, number)
  local nodes = problemsOf(self, alerts)
  local waiting = alertlib.count(alerts, "pending")
  local firing = #alerts.list - waiting
  table.insert(nodes, heading("alerts.firing", firing, if firing > 0 then "error" else "on_surface_variant"))

  for i, alert in alerts.list do
    if i == firing + 1 then
      table.insert(nodes, heading("alerts.pending", waiting, palette.warning()))
    end

    table.insert(nodes, entry(self, alert, alert == chosen, width))
  end

  table.insert(nodes, heading("alerts.normal", alerts.normal, "on_surface_variant"))
  local headings = #nodes - #alerts.list
  local height = headings * style.text(HEADING) + #alerts.list * style.text(ENTRY) + (#nodes - 1) * SPACE.md

  return nodes, height
end

local function fact(label: string, value: string, width: number): UiNode
  return ui.row({ key = label, gap = SPACE.md, align = "start" }, {
    ui.row({ width = style.text(FACT_WIDTH) }, {
      ui.label({ text = noctalia.tr(label), fontSize = TYPE.dense, color = "on_surface_variant" }),
    }),
    ui.label({
      text = value,
      fontSize = TYPE.caption,
      maxLines = 2,
      maxWidth = width - style.text(FACT_WIDTH) - SPACE.md,
    }),
  })
end

local function openInGrafana(self: Panel, alert: Alert)
  local connection = context.findConnection(self, alert.connection)

  if connection then
    context.openUrl(alertlib.link(alert, connection.url))
  end
end

local function facts(self: Panel, alert: Alert, width: number): UiNode
  local inner = width - 2 * SPACE.lg
  local children = {
    ui.row({ key = "name", width = inner, gap = SPACE.md, align = "center" }, {
      ui.glyph({ name = alarm.glyph(alert), size = style.GLYPH.lg, color = alarm.color(alert) }),
      ui.label({
        text = alert.name,
        fontSize = TYPE.title,
        fontWeight = "bold",
        maxLines = 2,
        maxWidth = inner - style.GLYPH.lg - style.text(OPEN_WIDTH),
      }),
      ui.spacer({ key = "gap", flexGrow = 1 }),
      ui.button({
        key = "open",
        text = noctalia.tr("menu.open"),
        glyph = "external-link",
        variant = "outline",
        controlSize = "sm",
        fontSize = TYPE.dense,
        onClick = function()
          openInGrafana(self, alert)
        end,
      }),
    }),
  }

  if alert.summary then
    table.insert(
      children,
      ui.label({
        key = "summary",
        text = alert.summary,
        fontSize = TYPE.caption,
        color = "on_surface_variant",
        maxLines = 4,
        maxWidth = inner,
      })
    )
  end

  if alert.since then
    local moment = text.time(alert.since, noctalia.nowMs() - alert.since)
    local label = if alert.state == "firing" then "alerts.since" else "alerts.pending_since"
    table.insert(
      children,
      fact(label, noctalia.tr("alerts.since_value", { age = text.age(alert.since), time = moment }), inner)
    )
  end

  if alert.count > 1 then
    local limit = alertlib.MOST_INSTANCES
    table.insert(
      children,
      fact("alerts.instances", if alert.count >= limit then `{limit}+` else `{alert.count}`, inner)
    )
  end

  table.insert(children, fact("alerts.rule", alert.place, inner))

  if #alert.labels > 0 then
    table.insert(children, fact("alerts.labels", table.concat(alert.labels, "   "), inner))
  end

  return outlined(self, frame("facts", width, children))
end

local function drawCard(self: Panel, card: Card, width: number, actions: cardView.Actions): UiNode
  local isOne = headline.count(self.states[card.id]) <= 1

  if isOne and summary.isSingle(self, card) then
    local height = if summary.isSeries(self, card) then SERIES_HEIGHT else summary.tileHeight()
    return summary.tile(self, card, 1, { width = width, height = height }, actions.click)
  end

  return cardView.draw(self, card, {
    index = 1,
    x = 0,
    y = 0,
    width = width,
    height = CARD_HEIGHT,
    row = { cards = {}, used = 0, body = 0 },
    place = 0,
    unit = 1,
    isQuiet = false,
    isFree = true,
  }, actions)
end

local function chosenOf(self: Panel): Alert?
  local list = listOf(self)

  for _, alert in list do
    if alert.id == self.alertId then
      return alert
    end
  end

  return list[1]
end

local function calm(self: Panel, alerts: types.Alerts?): UiNode
  local isOff = noctalia.getConfig("alerts") == "off"
  local hasProblem = alerts ~= nil and next(alerts.problems) ~= nil

  if isOff or hasProblem then
    local title = noctalia.tr(if isOff then "alerts.off" else "alerts.unread")
    return kit.empty(
      "bell-off",
      title,
      if isOff then noctalia.tr("alerts.off_hint") else M.status(self),
      nil,
      self.width
    )
  end

  local detail = if alerts then noctalia.trp("alerts.normal_count", alerts.normal) else noctalia.tr("card.waiting")

  return kit.empty("bell-check", noctalia.tr("alerts.none"), detail, nil, self.width)
end

-- `room` is what the screen leaves for the page. The second value says whether the list scrolls in it.
function M.page(self: Panel, room: number, actions: cardView.Actions): (UiNode, boolean)
  local alerts, chosen = self.alerts, chosenOf(self)

  if alerts == nil or chosen == nil then
    return calm(self, alerts), false
  end

  local left = math.min(style.text(LIST_WIDTH), self.width * LIST_PART)
  local right = self.width - left - SPACE.md
  local nodes, height = entries(self, alerts, chosen, left - 2 * SPACE.lg)
  local isLong = height + 2 * SPACE.lg > room
  local detail = { facts(self, chosen, right) }
  local card = if self.config then alertlib.cardOf(chosen, self.config.cards) else nil

  if card then
    table.insert(detail, drawCard(self, card, right, actions))
  end

  return ui.row({ key = "alerts", width = self.width, flexGrow = 1, gap = SPACE.md, align = "stretch" }, {
    outlined(self, if isLong then kit.pane("list", left, SPACE.md, nodes) else frame("list", left, nodes)),
    ui.column({ key = "chosen", width = right, gap = SPACE.md, align = "start" }, detail),
  }),
    isLong
end

return table.freeze(M)
