--!strict
-- [[widget]] The values of some cards in the bar, in the style of the shell's own system monitor.
-- It blinks until the first value is here. Click opens the card, middle click refreshes it and right click opens it in full.

local alarm = require("./ui/alarm.luau")
local alertlib = require("./lib/alerts.luau")
local cardlib = require("./lib/card.luau")
local chart = require("./ui/chart.luau")
local fixedCell = require("./ui/cell.luau")
local headline = require("./ui/headline.luau")
local keys = require("./lib/keys.luau")
local looks = require("./lib/look.luau")
local meter = require("./ui/meter.luau")
local palette = require("./ui/palette.luau")
local pulse = require("./shared/pulse.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local thresholds = require("./lib/thresholds.luau")
local types = require("./lib/types.luau")
local viewer = require("./lib/viewer.luau")

type Part = { value: headline.Headline?, state: types.CardState? }

-- As the designs of the Monitor widget.
local ICON, ICON_GAP, GAP = 15, 6, 10
local BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT = 6, 40, 10
local SPARK_WIDTH, SPARK_HEIGHT = 40, 16
local VERTICAL_FONT = style.TYPE.mini
local HOVER_INTERVAL_MS = 5000
local RESTING_MS = 1000 -- until the viewer says how long
local MOST_ALERTS = 3 -- in the tooltip
-- A tooltip has room for a few words.
local FAILURES: { [string]: string? } = {
  auth = "login",
  forbidden = "login",
  secret_missing = "login",
  transport = "server",
  timeout = "server",
  offline = "server",
}

local references: { string } = { viewer.setting("card", "") }
local seriesIndexes: { number } = { math.max(1, viewer.setting("series", 1) // 1) }

if viewer.setting("card2", "") ~= "" then
  table.insert(references, viewer.setting("card2", ""))
  table.insert(seriesIndexes, math.max(1, viewer.setting("series2", 1) // 1))
end

local isGraph = viewer.setting("display", "blocks") == "graph"
local look = looks.read()
local isHovered = false
local blink = pulse.new(RESTING_MS)
local nextTickAt = 0
local alerts: types.Alerts? = noctalia.state.get(keys.ALERTS)
local view: viewer.Viewer

local function spark(value: headline.Headline, color: string): UiNode?
  if value.segments == nil or #value.segments == 0 then
    return nil
  end

  return chart.spark(value.segments, {
    width = SPARK_WIDTH,
    height = SPARK_HEIGHT,
    buckets = value.buckets,
    color = color,
    reveal = 1,
    fill = 0.2,
    kind = look.chart,
  })
end

-- The small drawing before the number, as the "display" setting asks.
local function readout(value: headline.Headline, index: number): { UiNode }
  local accent = palette.severity(value.severity, palette.resource(index, look.colors))
  local share = value.progress

  if isGraph then
    local line = spark(value, accent)
    return if line then { line } else {}
  elseif share == nil then
    return {}
  end

  local level: meter.Level = { share = share, color = accent, width = BLOCKS_WIDTH, height = BLOCK_HEIGHT }

  return { meter.level(level, BLOCKS) }
end

-- What fits in a vertical bar: "24.1 K req/s" is "24.1K", because the number alone would be another value.
local function narrow(content: string): string
  local number, scale = string.match(content, "^(%S+) (%S+)")
  return if number and scale then number .. scale else content
end

local function cell(part: Part, index: number, isVertical: boolean): UiNode
  local value, state = part.value, part.state
  local color, content = "on_surface", "—"

  if value then
    content = if viewer.setting("show_unit", true) then value.full else value.number
    content = if isVertical then narrow(content) else content

    if viewer.setting("threshold_colors", true) then
      color = value.color
    end
  elseif state and state.status == "error" then
    content, color = "!", "error"
  else
    color = pulse.color(blink, color)
  end

  local children = if value and not isVertical then readout(value, index) else {}
  local width = if isVertical then 0 else math.max(0, viewer.setting("min_width", 0))
  local label: UiLabelProps = {
    text = content,
    fontSize = if isVertical then VERTICAL_FONT else nil,
    fontWeight = "medium",
    color = color,
  }
  table.insert(children, if width > 0 then fixedCell.new("value", width, "end", label) else ui.label(label))

  return ui.row({ gap = ICON_GAP, align = "center" }, children)
end

local function parts(): { Part }
  local list: { Part } = {}

  for i in view.cards do
    local index = seriesIndexes[view.settingOf[i]] or 1
    local state = viewer.state(view, i)
    list[i] = { value = headline.of(state, index), state = state }
  end

  return list
end

-- For a value that never came, and not for each refresh.
local function isWaiting(list: { Part }): boolean
  for i, part in list do
    if view.cards[i] and part.value == nil and (part.state == nil or part.state.status ~= "error") then
      return true
    end
  end

  return view.config == nil
end

local function worstSeverity(list: { Part }): number
  local worst = thresholds.OK

  for _, part in list do
    if part.value then
      worst = math.max(worst, part.value.severity)
    elseif part.state and part.state.status == "error" then
      worst = thresholds.CRITICAL
    end
  end

  return worst
end

local function reasonOf(state: types.CardState?): string?
  return if state and state.status == "error"
    then noctalia.tr(`widget.failed.{FAILURES[state.errorKind or ""] or "other"}`)
    else nil
end

local function cardRow(card: types.Card, part: Part): TooltipRow
  local value, state = part.value, part.state
  local title = cardlib.title(card)

  if value == nil then
    return { key = title, value = reasonOf(state) or noctalia.tr("card.waiting") }
  end

  -- With several series, the title of the card does not tell which one this is.
  return { key = if headline.count(state) > 1 then value.name else title, value = value.full }
end

-- Why the first old value is old, and how old. The others mostly share the connection and the reason.
local function oldRows(list: { Part }): { TooltipRow }
  for _, part in list do
    local state = part.state
    local reason = reasonOf(state)

    if part.value and state and state.fetchedAt and (reason or state.isStale) then
      local rows: { TooltipRow } = { { key = noctalia.tr("widget.updated"), value = text.age(state.fetchedAt) } }

      if reason then
        table.insert(rows, 1, { key = noctalia.tr("widget.error"), value = reason })
      end

      return rows
    end
  end

  return {}
end

-- All of them, or those of the card in the settings: several widgets would repeat the same count.
local function ownAlerts(): types.Alerts?
  return if references[1] == ""
    then alerts
    else alertlib.about(alerts, if view.config then view.config.cards else {}, view.cards)
end

local function alertRows(): { TooltipRow }
  local rows: { TooltipRow } = {}
  local known = ownAlerts()

  for _, alert in if known then known.list else {} do
    if alert.state == "firing" and #rows < MOST_ALERTS then
      table.insert(rows, { key = alert.name, value = text.age(alert.since) })
    end
  end

  return rows
end

local function tooltip(list: { Part }): { TooltipRow }
  local config = view.config
  local title = noctalia.tr("title")

  if config == nil then
    return { { key = title, value = noctalia.tr("widget.starting") } }
  end

  if #config.cards == 0 then
    return { { key = title, value = noctalia.tr("widget.no_cards") } }
  end

  local rows: { TooltipRow } = {}

  for i, part in list do
    local card = view.cards[i]

    if not card then
      table.insert(
        rows,
        { key = title, value = noctalia.tr("widget.not_found", { card = references[view.settingOf[i]] }) }
      )
      continue
    end

    table.insert(rows, cardRow(card, part))
  end

  for _, row in oldRows(list) do
    table.insert(rows, row)
  end

  for _, row in alertRows() do
    table.insert(rows, row)
  end

  for _, button in { "click", "middle", "right" } do
    table.insert(rows, { key = noctalia.tr(`widget.button.{button}`), value = noctalia.tr(`widget.action.{button}`) })
  end

  return rows
end

-- In place of the icon: how many alerts fire.
local function bell(known: types.Alerts): UiNode
  local color = alarm.worst(known)

  return ui.row({ key = "bell", gap = style.SPACE.xs, align = "center" }, {
    ui.glyph({ name = alarm.BELL, size = ICON, color = color }),
    ui.label({ text = tostring(alertlib.count(known, "firing")), fontWeight = "bold", color = color }),
  })
end

local function paint()
  local isVertical = barWidget.isVertical()
  local list = parts()
  local children: { UiNode } = {}

  local known = ownAlerts()
  pulse.set(blink, isWaiting(list))

  if known and viewer.setting("show_alerts", true) and alertlib.count(known, "firing") > 0 then
    table.insert(children, bell(known))
  elseif viewer.setting("show_glyph", true) then
    local color = palette.severity(worstSeverity(list), if blink.isBusy then "primary" else "on_surface_variant")
    table.insert(children, pulse.glyph(blink, viewer.setting("glyph", "chart-line"), ICON, color))
  end

  local label = viewer.setting("label", "")

  if label ~= "" and not isVertical then
    table.insert(children, ui.label({ text = label, color = "on_surface_variant" }))
  end

  for i, part in list do
    table.insert(children, cell(part, i, isVertical))
  end

  barWidget.render(
    if isVertical
      then ui.column({ gap = style.SPACE.xs / 2, align = "center" }, children)
      else ui.row({ gap = if #list > 1 then GAP else ICON_GAP, align = "center" }, children)
  )
  barWidget.setTooltip(tooltip(list))
end

function update()
  local now = noctalia.nowMs()

  if now >= nextTickAt or not pulse.isMoving(blink) then
    style.follow()
    look = looks.read()
    local wait = viewer.tick(view)
    wait = if isHovered then math.min(wait, HOVER_INTERVAL_MS) else wait
    nextTickAt = now + wait
    pulse.set(blink, blink.isBusy, wait)
  end

  paint()
end

function onHover(entered: any)
  isHovered = entered == true or entered == "true"

  if isHovered then
    paint()
  end
end

function onClick()
  viewer.openPanel(view, false)
end

function onMiddleClick()
  viewer.beat(view, true)
end

function onRightClick()
  viewer.openPanel(view, true)
end

style.follow()
view = viewer.new("bar", references, paint)

noctalia.state.watch(keys.ALERTS, function(value)
  alerts = value
  paint()
end)

paint()
