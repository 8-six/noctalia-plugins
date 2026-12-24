--!strict
-- [[widget]] One or two card values in the bar, in the style of the shell's own system monitor.
-- Click opens the card, middle click refreshes it and right click edits it.

local cardlib = require("./lib/card.luau")
local chart = require("./ui/chart.luau")
local fixedCell = require("./ui/cell.luau")
local headline = require("./ui/headline.luau")
local palette = require("./ui/palette.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local thresholds = require("./lib/thresholds.luau")
local types = require("./lib/types.luau")
local viewer = require("./lib/viewer.luau")

local GAUGE_WIDTH, GAUGE_HEIGHT = style.SPACE.xs, style.TYPE.body
local SPARK_WIDTH, SPARK_HEIGHT = 40, 16
local VERTICAL_FONT = style.TYPE.mini
local HOVER_INTERVAL_MS = 5000

local function setting(key: string, fallback: any): any
  local value = noctalia.getConfig(key)
  return if value == nil or value == "" then fallback else value
end

local references: { string } = { setting("card", "") }
local seriesIndexes: { number } = { math.max(1, setting("series", 1) // 1) }

if setting("card2", "") ~= "" then
  table.insert(references, setting("card2", ""))
  table.insert(seriesIndexes, math.max(1, setting("series2", 1) // 1))
end

local display: string = setting("display", "gauge")
local isHovered = false
local view: viewer.Viewer

type Part = { value: headline.Headline?, state: types.CardState? }

local function gauge(progress: number, color: string): UiNode
  return ui.column({
    width = GAUGE_WIDTH,
    height = GAUGE_HEIGHT,
    radius = style.round(GAUGE_WIDTH),
    fill = "on_surface/0.16",
    justify = "end",
  }, {
    ui.box({
      width = GAUGE_WIDTH,
      height = math.max(1, GAUGE_HEIGHT * progress),
      radius = style.round(GAUGE_WIDTH),
      fill = color,
    }),
  })
end

local function spark(value: headline.Headline, color: string): UiNode?
  local low, high = math.huge, -math.huge

  for _, segment in value.segments or {} do
    for _, sample in segment.values do
      low, high = math.min(low, sample), math.max(high, sample)
    end
  end

  if low > high then
    return nil
  end

  return chart.spark(value.segments or {}, low, high, {
    width = SPARK_WIDTH,
    height = SPARK_HEIGHT,
    buckets = value.buckets,
    color = color,
    reveal = 1,
    fill = 0.2,
  })
end

-- The small drawing before the number, as the "display" setting asks.
local function readout(value: headline.Headline, color: string): { UiNode }
  local accent = if color == "on_surface" then "primary" else color

  if display == "gauge" and value.progress then
    return { gauge(value.progress, accent) }
  end

  local line = if display == "graph" then spark(value, accent) else nil

  return if line then { line } else {}
end

local function cell(part: Part, isVertical: boolean): UiNode
  local value, state = part.value, part.state
  local color, content = "on_surface", "—"

  if value then
    content = if setting("show_unit", true) then value.full else value.number

    if setting("threshold_colors", true) then
      color = value.color
    end
  elseif state and state.status == "error" then
    content, color = "!", "error"
  end

  local children = if value and not isVertical then readout(value, color) else {}
  local width = if isVertical then 0 else math.max(0, setting("min_width", 0))
  local label: UiLabelProps = {
    text = content,
    fontSize = if isVertical then VERTICAL_FONT else nil,
    fontWeight = "medium",
    color = color,
  }
  table.insert(children, if width > 0 then fixedCell.new("value", width, "end", label) else ui.label(label))

  return ui.row({ gap = style.SPACE.xs, align = "center" }, children)
end

local function parts(): { Part }
  local list: { Part } = {}

  for i, index in seriesIndexes do
    local state = viewer.state(view, i)
    list[i] = { value = headline.of(state, index), state = state }
  end

  return list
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
    local card, state = view.cards[i], part.state

    if not card then
      table.insert(rows, { key = title, value = noctalia.tr("widget.not_found", { card = references[i] }) })
      continue
    end

    local age = if state and state.fetchedAt then text.age(state.fetchedAt) else noctalia.tr("card.waiting")
    table.insert(rows, { key = cardlib.title(card), value = age })

    if part.value then
      table.insert(rows, { key = part.value.name, value = part.value.full })
    end

    if state and state.status == "error" then
      table.insert(rows, { key = noctalia.tr("widget.error"), value = text.errorTitle(state.errorKind) })
    end
  end

  table.insert(rows, { key = noctalia.tr("widget.hint"), value = "" })

  return rows
end

local function paint()
  local isVertical = barWidget.isVertical()
  local list = parts()
  local children: { UiNode } = {}

  if setting("show_glyph", true) then
    local color = palette.severity(worstSeverity(list), "on_surface")
    table.insert(children, ui.glyph({ name = setting("glyph", "chart-line"), size = style.GLYPH.sm, color = color }))
  end

  local label = setting("label", "")

  if label ~= "" and not isVertical then
    table.insert(children, ui.label({ text = label, color = "on_surface_variant" }))
  end

  for i, part in list do
    if i > 1 and not isVertical then
      table.insert(children, ui.box({ width = style.BORDER, height = style.SPACE.md, fill = "outline_variant" }))
    end

    table.insert(children, cell(part, isVertical))
  end

  barWidget.render(
    if isVertical
      then ui.column({ gap = style.SPACE.xs / 2, align = "center" }, children)
      else ui.row({ gap = style.SPACE.sm, align = "center" }, children)
  )
  barWidget.setTooltip(tooltip(list))
end

function update()
  style.follow(1)
  local wait = viewer.tick(view)
  noctalia.setUpdateInterval(if isHovered then math.min(wait, HOVER_INTERVAL_MS) else wait)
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

style.follow(1)
view = viewer.new("bar", references, paint)
paint()
