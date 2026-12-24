--!strict
-- The inside of a card, whatever its state: data, loading, nothing to show, or an error with a way
-- out. The panel, the editor's preview and the desktop widget draw it the same way.

local chart = require("./chart.luau")
local columnchart = require("./columnchart.luau")
local legend = require("./legend.luau")
local modelLib = require("../lib/model.luau")
local motion = require("./motion.luau")
local readouts = require("./readouts.luau")
local stack = require("./stack.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local types = require("../lib/types.luau")

type Model = types.Model
type CardState = types.CardState

export type Action = { label: string, glyph: string?, run: () -> () }

export type Props = {
  state: CardState?,
  width: number,
  height: number,
  padding: number,
  tween: readouts.Tween,
  focus: number?,
  column: number?,
  onColumn: ((column: number?) -> ())?,
  onFocus: ((index: number?) -> ())?,
  actions: { Action },
}

local PULSE_MS = 1400
local AXIS_MIN_HEIGHT = 90
local LEGEND_ROW = 28
local BADGE_MIN_HEIGHT = 130
local SKELETON_BARS = table.freeze({ 0.35, 0.55, 0.45, 0.7, 0.6, 0.85, 0.65, 0.9, 0.75, 0.6, 0.8, 0.5 })
local ERROR_GLYPHS: { [string]: string } = {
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
  local radius = style.radius(style.CORNER.xs, style.cornerScale())
  local inner = props.width - 2 * props.padding
  local barsHeight = math.max(16, props.height - 48)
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
    ui.box({ width = 120, height = 28, radius = radius, fill = fill }),
    ui.row({ height = barsHeight, gap = gap, align = "end" }, bars),
  })
end

local function actionButtons(actions: { Action }): { UiNode }
  local buttons: { UiNode } = {}

  for i, action in actions do
    local button = ui.button({
      key = `action{i}`,
      text = action.label,
      glyph = action.glyph,
      controlSize = "sm",
      variant = if i == 1 then "secondary" else "ghost",
      onClick = action.run,
    })
    table.insert(buttons, button)
  end

  return buttons
end

local function sentence(content: string, size: number, color: string, width: number, lines: number): UiNode
  return ui.label({
    text = content,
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
    width = 40,
    height = 40,
    radius = style.FULL,
    fill = `{color}/0.14`,
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = glyph, size = 20, color = color }) })
end

local function message(props: Props, glyph: string, color: string, title: string, detail: string?): UiNode
  local inner = props.width - 2 * props.padding
  local isTall = props.height >= BADGE_MIN_HEIGHT
  local children: { UiNode } = {}

  if isTall then
    table.insert(children, badge(glyph, color))
  end

  table.insert(children, sentence(title, style.TYPE.body, "on_surface", inner, 2))

  if detail then
    table.insert(children, sentence(detail, style.TYPE.caption, "on_surface_variant", inner, if isTall then 3 else 2))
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

local function charted(props: Props, model: Model, reveal: number): UiNode
  local legendProps: legend.Props = {
    model = model,
    width = props.width - 2 * props.padding,
    maxRows = math.clamp((props.height - AXIS_MIN_HEIGHT) // LEGEND_ROW, 1, 3),
    focus = props.focus,
    onFocus = props.onFocus,
  }
  local drawChart = if model.kind == "barchart" then columnchart.draw else chart.draw
  local top = legend.height(legendProps) + style.SPACE.sm
  local chartHeight = math.max(24, props.height - top)

  return stack.new(props.width, props.height, {
    stack.at(props.padding, 0, legend.draw(legendProps, props.tween)),
    stack.at(
      0,
      top,
      drawChart({
        model = model,
        width = props.width,
        height = chartHeight,
        reveal = reveal,
        focus = props.focus,
        column = props.column,
        hasAxis = chartHeight >= AXIS_MIN_HEIGHT,
        onColumn = props.onColumn,
      })
    ),
  }, model.kind)
end

local function content(props: Props, model: Model): UiNode
  return ui.column(
    { key = "text", width = props.width, height = props.height, paddingH = props.padding, clip = true },
    {
      ui.markdown({ text = model.content or "" }),
    }
  )
end

local DRAW: { [string]: (Model, readouts.Box) -> UiNode } = {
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

  return draw(
    model,
    { width = props.width, height = props.height, padding = props.padding, tween = props.tween, reveal = reveal }
  )
end

function M.draw(props: Props): UiNode
  local state = props.state

  if state == nil or M.isWaiting(state) then
    return skeleton(props)
  end

  local model = state.model

  if model == nil then
    local glyph = ERROR_GLYPHS[state.errorKind or ""] or "alert-triangle"
    return message(props, glyph, "error", text.errorTitle(state.errorKind), text.errorDetail(state))
  end

  if not modelLib.hasData(model) then
    local quiet = table.clone(props)
    quiet.actions = {}

    return message(
      quiet,
      "chart-dots",
      "on_surface_variant",
      noctalia.tr("card.no_data"),
      noctalia.tr("card.no_data_hint")
    )
  end

  return data(props, model)
end

return table.freeze(M)
