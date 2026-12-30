--!strict
-- The inside of a card, whatever its state: data, loading, nothing to show, or an error with a way
-- out. The panel, the editor's preview and the desktop widget draw it the same way.

local chart = require("./chart.luau")
local columnchart = require("./columnchart.luau")
local interaction = require("../lib/interaction.luau")
local kit = require("./kit.luau")
local legend = require("./legend.luau")
local looks = require("../lib/look.luau")
local models = require("../lib/model.luau")
local motion = require("../shared/motion.luau")
local readouts = require("./readouts.luau")
local stack = require("../shared/stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local tokens = require("../shared/tokens.luau")
local types = require("../lib/types.luau")

type Model = types.Model
type CardState = types.CardState

export type Action = { label: string, glyph: string?, run: () -> () }

type Props = {
  state: CardState?,
  width: number,
  height: number,
  padding: number,
  tween: readouts.Tween,
  look: looks.Look,
  chart: interaction.State,
  events: interaction.Events?,
  moment: number?, -- where the pointer is in another card
  actions: { Action },
  isQuiet: boolean?, -- something else on the screen already explains the error
}

local PULSE_MS = 4 * tokens.ANIMATION_MS.slow
local AXIS_MIN_HEIGHT, MIN_PLOT = 90, 108 -- the legend grows only while the plot keeps this much
local LEGEND_ROW = 32 -- an entry and the gap under it
local BADGE = style.CONTROL.md
local QUIET_OPACITY = 0.45
local BADGE_MIN_HEIGHT, DETAIL_MIN_HEIGHT = 130, 104
local SKELETON_BARS = table.freeze({ 0.35, 0.55, 0.45, 0.7, 0.6, 0.85, 0.65, 0.9, 0.75, 0.6, 0.8, 0.5 })
local ERROR_GLYPHS: { [string]: string? } = {
  auth = "lock",
  forbidden = "lock",
  secret_missing = "key",
  offline = "wifi-off",
  transport = "plug-connected-x",
  timeout = "clock-exclamation",
  var_unresolved = "variable",
  no_connection = "plug-connected-x",
  notfound = "file-unknown",
}

local M = {}

function M.isWaiting(state: CardState?): boolean
  return state == nil or (state.model == nil and state.status ~= "error")
end

-- A soft pulse while the first answer is on its way.
local function skeleton(props: Props): UiNode
  local wave = math.sin(noctalia.nowMs() % PULSE_MS / PULSE_MS * 2 * math.pi)
  local fill = string.format("on_surface/%.3f", 0.07 + 0.025 * wave)
  local radius = style.radius(style.RADIUS.sm)
  local inner = props.width - 2 * props.padding
  local barsHeight = math.max(16, props.height - 2 * style.SPACE.xl)
  local bars = table.create(#SKELETON_BARS) :: { UiNode }
  local gap = style.SPACE.sm

  for i, size in SKELETON_BARS do
    bars[i] = ui.box({
      key = `bar{i}`,
      width = (inner - gap * (#SKELETON_BARS - 1)) / #SKELETON_BARS,
      height = math.floor(barsHeight * size),
      radius = radius,
      fill = fill,
    })
  end

  return ui.column({
    key = "skeleton",
    width = props.width,
    height = props.height,
    paddingH = props.padding,
    gap = style.SPACE.md,
    align = "start",
  }, {
    ui.box({ width = props.width / 4, height = style.TYPE.header, radius = radius, fill = fill }),
    ui.row({ height = barsHeight, gap = gap, align = "end" }, bars),
  })
end

local function actionButtons(actions: { Action }): { UiNode }
  local buttons: { UiNode } = {}

  for i, action in actions do
    local button = ui.button({
      key = `action{i}`,
      text = kit.besideGlyph(action.label, action.glyph),
      glyph = action.glyph,
      controlSize = "sm",
      variant = if i == 1 then "outline" else "ghost",
      onClick = action.run,
    })
    table.insert(buttons, button)
  end

  return buttons
end

local function content(props: Props, model: Model): UiNode
  return ui.column(
    { key = "text", width = props.width, height = props.height, paddingH = props.padding, clip = true },
    {
      ui.markdown({ text = model.content or "" }),
    }
  )
end

local function sentence(words: string, size: number?, color: string, width: number, lines: number): UiNode
  return ui.label({
    text = words,
    fontSize = size,
    fontWeight = if color == "on_surface" then "semibold" else "normal",
    color = color,
    textAlign = "center",
    maxWidth = width,
    maxLines = lines,
  })
end

local function badge(glyph: string, color: string): UiNode
  return ui.row({
    key = "badge",
    width = BADGE,
    height = BADGE,
    radius = style.round(BADGE),
    fill = `{color}/0.14`,
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = glyph, size = style.GLYPH.lg, color = color }) })
end

local function message(props: Props, glyph: string, color: string, title: string, detail: string?): UiNode
  local inner = props.width - 2 * props.padding
  local isTall = props.height >= BADGE_MIN_HEIGHT
  local children: { UiNode } = {}

  if isTall then
    table.insert(children, badge(glyph, color))
  end

  table.insert(children, sentence(title, style.TYPE.body, "on_surface", inner, 2))

  if detail and (#props.actions == 0 or props.height >= DETAIL_MIN_HEIGHT) then
    table.insert(children, sentence(detail, style.TYPE.mini, "on_surface_variant", inner, if isTall then 3 else 2))
  end

  if #props.actions > 0 then
    table.insert(
      children,
      ui.row({ key = "actions", gap = style.SPACE.sm, justify = "center" }, actionButtons(props.actions))
    )
  end

  return ui.column({
    key = "message",
    width = props.width,
    height = props.height,
    paddingH = props.padding,
    gap = style.SPACE.sm,
    align = "center",
    justify = "center",
  }, children)
end

-- A card waiting for something fixed elsewhere.
local function quiet(props: Props, glyph: string): UiNode
  return ui.row({
    key = "quiet",
    width = props.width,
    height = props.height,
    align = "center",
    justify = "center",
    opacity = QUIET_OPACITY,
  }, { ui.glyph({ name = glyph, size = style.GLYPH.lg, color = "on_surface_variant" }) })
end

local function charted(props: Props, model: Model, reveal: number): UiNode
  local look, inner = props.look, props.width - 2 * props.padding
  local legendProps: legend.Props = {
    model = model,
    width = inner,
    maxRows = math.clamp((props.height - MIN_PLOT) // style.text(LEGEND_ROW), 1, look.legendRows),
    look = look,
    state = props.chart,
    events = props.events,
  }
  local legendHeight = legend.height(legendProps)
  local taken = if legendHeight > 0 then legendHeight + style.SPACE.md else 0
  local chartHeight = math.max(24, props.height - taken)
  local isBelow = look.legend == "bottom" and not legend.isHeadline(model)

  local chartProps: chart.Props = {
    model = model,
    width = inner,
    height = chartHeight,
    reveal = reveal,
    look = look,
    state = props.chart,
    events = props.events,
    moment = props.moment,
    hasAxis = look.hasAxis and chartHeight >= AXIS_MIN_HEIGHT,
  }

  local drawn = if model.kind == "barchart" then columnchart.draw(chartProps) else chart.draw(chartProps)
  local layers = { stack.at(props.padding, if isBelow then 0 else taken, drawn) }

  if legendHeight > 0 then
    local y = if isBelow then chartHeight + style.SPACE.md else 0
    -- Under the chart, so that a tooltip taller than the plot covers it.
    table.insert(layers, 1, stack.at(props.padding, y, legend.draw(legendProps, props.tween)))
  end

  return stack.new(props.width, props.height, layers, model.kind)
end

local DRAW: { [string]: ((Model, readouts.Box) -> UiNode)? } = {
  stat = readouts.stat,
  gauge = readouts.gauge,
  bargauge = readouts.bars,
  piechart = readouts.pie,
  table = readouts.table,
}

local function data(props: Props, model: Model): UiNode
  local reveal = props.tween("reveal", 1, motion.REVEAL)

  if model.kind == "text" then
    return content(props, model)
  end

  if model.kind == "timeseries" or model.kind == "barchart" then
    return charted(props, model, reveal)
  end

  local draw = DRAW[model.kind]

  if draw == nil then
    return message(
      props,
      "puzzle-off",
      "on_surface_variant",
      noctalia.tr("card.unsupported", { type = model.kind }),
      nil
    )
  end

  return draw(model, {
    width = props.width,
    height = props.height,
    padding = props.padding,
    tween = props.tween,
    reveal = reveal,
    look = props.look,
    state = props.chart,
    events = props.events,
  })
end

function M.draw(props: Props): UiNode
  local state = props.state

  if state == nil or M.isWaiting(state) then
    return skeleton(props)
  end

  local model = state.model

  if model == nil then
    local glyph = ERROR_GLYPHS[state.errorKind or ""] or "alert-triangle"

    if props.isQuiet then
      return quiet(props, glyph)
    end

    return message(props, glyph, "error", text.errorTitle(state.errorKind), text.errorDetail(state))
  end

  if not models.hasData(model) then
    local plain = table.clone(props)
    plain.actions = {}

    return message(
      plain,
      "chart-dots",
      "on_surface_variant",
      noctalia.tr("card.no_data"),
      noctalia.tr("card.no_data_hint")
    )
  end

  return data(props, model)
end

return table.freeze(M)
