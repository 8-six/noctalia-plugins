--!strict
-- One card over the whole panel, with a time range that is not saved.

local cardView = require("./card.luau")
local cardlib = require("../lib/card.luau")
local context = require("./context.luau")
local interaction = require("../lib/interaction.luau")
local kit = require("../ui/kit.luau")
local limits = require("../lib/limits.luau")
local looks = require("../lib/look.luau")
local picker = require("./picker.luau")
local preview = require("./preview.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel

export type Tools = {
  open: (card: types.Card) -> (), -- in Grafana
  hasValue: (card: types.Card) -> boolean,
  copy: (card: types.Card) -> (),
}

type View = {
  id: string,
  from: string?, -- one of the usual ranges, or nil for the card's own
  zooms: { types.Range }, -- ranges dragged on the chart, the last one shown
}

local HEIGHT, EXPANDED_HEIGHT = 640, 720
local SHORT_HEIGHT = 340 -- a dial or a number gains nothing from more
local TABLE_ROW, TABLE_HEAD = 32, 24
-- The header, the ranges and the frame of the card.
local CHROME = 3 * style.CONTROL.lg + 2 * style.SPACE.md + 2 * style.SPACE.lg
local TALL = "lg"
local SHORT_KINDS: { [string]: boolean } = { stat = true, gauge = true, piechart = true, bargauge = true }
local BAR_ROW = 40

local M = {}

local views: { [Panel]: View } = setmetatable({}, { __mode = "k" }) :: any

local function patchFor(view: View): any
  local patch: any = { span = 2, height = TALL }
  local zoom = view.zooms[#view.zooms]

  if zoom then
    patch.range = zoom
  elseif view.from then
    patch.range = { from = view.from, to = "now" }
  end

  return patch
end

local function load(self: Panel, view: View)
  interaction.leave(context.cardUi(self, "preview").chart)
  context.requestPreview(self, { id = view.id, patch = patchFor(view) }, true)
end

local function show(self: Panel, card: types.Card, view: View)
  views[self] = view
  local before = context.cardUi(self, card.id).chart
  local chart = context.cardUi(self, "preview").chart
  interaction.clear(chart)
  -- The series picked in the grid is still the one of interest.
  chart.focus = before.focus
  context.go(self, "detail")
  load(self, view)
  local current = self.preview

  if current then
    current.state = self.states[card.id]
  end
end

function M.open(self: Panel, card: types.Card)
  local effective = cardlib.effective(card)
  local isPreset = picker.isPreset(effective.from, effective.to)
  show(self, card, { id = card.id, from = if isPreset then effective.from else nil, zooms = {} })
end

local function rangeOf(from: number, to: number): types.Range
  return { from = tostring(math.floor(from)), to = tostring(math.floor(to)) }
end

-- Opens at a range dragged on the card, in ms.
function M.openRange(self: Panel, card: types.Card, from: number, to: number)
  local effective = cardlib.effective(card)
  local isPreset = picker.isPreset(effective.from, effective.to)
  show(self, card, {
    id = card.id,
    from = if isPreset then effective.from else nil,
    zooms = { rangeOf(from, to) },
  })
end

function M.card(self: Panel): types.Card?
  local view = views[self]
  return if view then context.findCard(self, view.id) else nil
end

-- As tall as the content deserves: a dial in the middle of an empty page looks broken.
local function heightFor(self: Panel, card: types.Card): number
  local state = if self.preview then self.preview.state else nil
  local model = if state then state.model else nil
  local kind = if model then model.kind else cardlib.kind(card)
  local most = math.min(if self.isExpanded then EXPANDED_HEIGHT else HEIGHT, self.maxHeight - CHROME)

  if model and model.table and kind == "table" then
    return math.clamp(style.text(TABLE_HEAD) + model.table.total * style.text(TABLE_ROW), SHORT_HEIGHT, most)
  end

  if SHORT_KINDS[kind] then
    local items = if model and model.items then #model.items else 0
    return math.clamp(items * style.text(BAR_ROW), math.min(SHORT_HEIGHT, most), most)
  end

  return most
end

local function rangeBar(self: Panel, view: View): { UiNode }
  local isZoomed = #view.zooms > 0

  local function zoomOut()
    table.remove(view.zooms)
    load(self, view)
  end

  -- Something is always marked: a range that is not in the list shows as "other".
  local isOther = isZoomed or view.from == nil

  local bar = {
    picker.rangeStrip(if isOther then picker.CUSTOM else view.from, isOther, function(from)
      if from == picker.CUSTOM then
        return
      end

      view.from, view.zooms = from, {}
      load(self, view)
    end, self.width),
  }

  if isZoomed then
    local label = noctalia.tr("detail.zoom_out")
    table.insert(
      bar,
      if self.isExpanded
        then kit.button("zoom-out", label, "zoom-out", "ghost", zoomOut)
        else kit.iconButton("zoom-out", "zoom-out", label, zoomOut)
    )
  end

  table.insert(bar, ui.spacer({ key = "gap", flexGrow = 1 }))

  return bar
end

-- `isShort` leaves the words to the tooltip.
local function toggle(key: string, glyph: string, isOn: boolean, hint: string, isShort: boolean, run: () -> ()): UiNode
  return ui.button({
    key = key,
    text = if isShort then nil else noctalia.tr(`detail.{key}`),
    glyph = glyph,
    variant = if isOn then "secondary" else "outline",
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    tooltip = hint,
    onClick = run,
  })
end

local function pin(self: Panel, card: types.Card, isOn: boolean)
  context.send(self, "card.pin", { id = card.id, isOn = isOn }, function(reply)
    if not reply.ok then
      context.sayFailure(self, reply)
    elseif isOn then
      context.say(self, noctalia.tr("detail.pinned"))
    end
  end)
end

local function warn(self: Panel, card: types.Card, limit: types.Limit?)
  context.send(self, "card.update", { id = card.id, patch = { warn = limit or "" } })
end

-- What the card does outside the panel: its value in the bar, and a notification at its limit.
local function choices(self: Panel, card: types.Card, isShort: boolean): { UiNode }
  local isPinned = self.config ~= nil and table.find(self.config.layout.bar or {}, card.id) ~= nil
  local buttons = {
    toggle(
      "pin",
      if isPinned then "pin-filled" else "pin",
      isPinned,
      noctalia.tr("detail.pin_hint"),
      isShort,
      function()
        pin(self, card, not isPinned)
      end
    ),
  }
  local state = self.states[card.id]
  local model = if state then state.model else nil
  local steps = if model then model.thresholds else nil
  local limit = card.warn or limits.available(steps)[1]

  if limit then
    local isOn = card.warn ~= nil
    local value = text.value(limits.valueOf(steps, limit), if model then model.unit else nil, nil)
    local hint = noctalia.tr(if isOn then "detail.warn_on" else "detail.warn_hint", { value = value })
    table.insert(
      buttons,
      toggle("warn", if isOn then "bell-filled" else "bell", isOn, hint, isShort, function()
        warn(self, card, if isOn then nil else limit)
      end)
    )
  end

  return buttons
end

function M.draw(self: Panel, actions: cardView.Actions, tools: Tools): UiNode
  local view, card = views[self], M.card(self)

  if view == nil or card == nil then
    context.go(self, "grid")
    return ui.spacer({ flexGrow = 1 })
  end

  local bar = rangeBar(self, view)

  local isShort = #view.zooms > 0 and not self.isExpanded

  for _, button in choices(self, card, isShort) do
    table.insert(bar, button)
  end

  if tools.hasValue(card) then
    table.insert(
      bar,
      kit.iconButton("copy", "copy", noctalia.tr("menu.copy"), function()
        tools.copy(card)
      end)
    )
  end

  if cardlib.isImport(card) then
    local function open()
      tools.open(card)
    end

    -- The way back from a range needs the room of the words in the small panel.
    local label = noctalia.tr("menu.open")
    table.insert(
      bar,
      if isShort
        then kit.iconButton("open", "external-link", label, open)
        else kit.button("open", label, "external-link", "ghost", open)
    )
  end

  return ui.column({ flexGrow = 1, gap = style.SPACE.md }, {
    ui.row({ key = "ranges", gap = style.SPACE.sm, align = "center" }, bar),
    preview.draw(self, {
      title = cardlib.title(card),
      width = self.width,
      height = heightFor(self, card),
      look = looks.detailed(looks.forCard(self.look, card.look)),
      actions = cardView.errorActions(card, if self.preview then self.preview.state else nil, actions, function()
        load(self, view)
      end),
      onZoom = function(from, to)
        table.insert(view.zooms, rangeOf(from, to))
        load(self, view)
      end,
    }),
  })
end

return table.freeze(M)
