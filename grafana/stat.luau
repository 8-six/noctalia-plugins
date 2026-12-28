--!strict
-- [[widget]] One or two card values in the bar, in the style of the shell's own system monitor.
-- Click opens the card, middle click refreshes it and right click opens it in full.

local cardlib = require("./lib/card.luau")
local chart = require("./ui/chart.luau")
local fixedCell = require("./ui/cell.luau")
local headline = require("./ui/headline.luau")
local looks = require("./lib/look.luau")
local meter = require("./ui/meter.luau")
local palette = require("./ui/palette.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local thresholds = require("./lib/thresholds.luau")
local types = require("./lib/types.luau")
local viewer = require("./lib/viewer.luau")

type Part = { value: headline.Headline?, state: types.CardState? }

-- As the designs of the Monitor widget.
local ICON, ICON_GAP, GAP = 15, 6, 10
local BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT = 6, 40, 10
local TUBE_WIDTH, TUBE_HEIGHT = 6, 24
local UNDERLINE_WIDTH, UNDERLINE_HEIGHT, UNDERLINE_ICON = 26, 4, 16
local SPARK_WIDTH, SPARK_HEIGHT = 40, 16
local VERTICAL_FONT = style.TYPE.mini
local HOVER_INTERVAL_MS = 5000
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

local display: string = viewer.setting("display", "blocks")
local look = looks.read()
local isHovered = false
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

local function icon(size: number, color: string): UiNode
  return ui.glyph({ name = viewer.setting("glyph", "chart-line"), size = size, color = color })
end

-- The small drawing before the number, as the "display" setting asks.
local function readout(value: headline.Headline, index: number): { UiNode }
  local accent = palette.severity(value.severity, palette.resource(index, look.palette))
  local share = value.progress

  if display == "graph" then
    local line = spark(value, accent)
    return if line then { line } else {}
  elseif share == nil or display == "text" then
    return {}
  elseif display == "gauge" then
    return { meter.tube(share, accent, TUBE_WIDTH, TUBE_HEIGHT) }
  elseif display == "underline" then
    local bar = meter.bar(share, accent, UNDERLINE_WIDTH, UNDERLINE_HEIGHT)
    return if viewer.setting("show_glyph", true)
      then {
        ui.column({ gap = style.SPACE.xs, align = "center" }, { icon(UNDERLINE_ICON, "on_surface_variant"), bar }),
      }
      else { bar }
  end

  local level: meter.Level = { share = share, color = accent, width = BLOCKS_WIDTH, height = BLOCK_HEIGHT }

  return { meter.level(look.meter, level, BLOCKS) }
end

local function cell(part: Part, index: number, isVertical: boolean): UiNode
  local value, state = part.value, part.state
  local color, content = "on_surface", "—"

  if value then
    content = if viewer.setting("show_unit", true) then value.full else value.number

    if viewer.setting("threshold_colors", true) then
      color = value.color
    end
  elseif state and state.status == "error" then
    content, color = "!", "error"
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
      table.insert(rows, { key = title, value = noctalia.tr("widget.not_found", { card = references[i] }) })
      continue
    end

    table.insert(rows, cardRow(card, part))
  end

  for _, row in oldRows(list) do
    table.insert(rows, row)
  end

  for _, button in { "click", "middle", "right" } do
    table.insert(rows, { key = noctalia.tr(`widget.button.{button}`), value = noctalia.tr(`widget.action.{button}`) })
  end

  return rows
end

local function paint()
  local isVertical = barWidget.isVertical()
  local list = parts()
  local children: { UiNode } = {}

  if viewer.setting("show_glyph", true) and (isVertical or display ~= "underline") then
    table.insert(children, icon(ICON, palette.severity(worstSeverity(list), "on_surface_variant")))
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
  style.follow(1)
  look = looks.read()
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
