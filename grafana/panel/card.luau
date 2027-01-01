--!strict
-- One card of the grid: frame, title, what Grafana changed, and its body.

local alarm = require("../ui/alarm.luau")
local body = require("../ui/body.luau")
local cards = require("../lib/card.luau")
local context = require("./context.luau")
local interaction = require("../lib/interaction.luau")
local layout = require("../lib/layout.luau")
local looks = require("../lib/look.luau")
local motion = require("../shared/motion.luau")
local palette = require("../ui/palette.luau")
local resize = require("./resize.luau")
local stack = require("../shared/stack.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card
type CardState = types.CardState

-- Where the grid puts the card.
export type Slot = {
  index: number, -- in the whole grid
  x: number,
  y: number,
  width: number,
  height: number,
  row: layout.Row,
  place: number, -- in the row
  unit: number, -- pixels of one twelfth of the grid, with its gap
  isFree: boolean?, -- its place is not in a row, so it has no edges to drag
  isQuiet: boolean, -- a banner already tells what is wrong with its connection
}

export type Actions = {
  click: (card: Card) -> (), -- on what is not the chart: opens it, if the settings say so
  clickChart: (card: Card) -> (), -- the second of two opens the card
  open: (card: Card) -> (),
  edit: (card: Card) -> (),
  delete: (card: Card) -> (),
  fixConnection: (card: Card) -> (),
  zoom: (card: Card, from: number, to: number) -> (), -- a range in ms
}

type Memo = { signature: { any }, node: UiNode }

local HEADER, NOTICE = style.CONTROL.lg, style.CONTROL.lg
local ICON = style.CONTROL.sm
local ACTIONS_WIDTH = 3 * ICON -- also room for the age of the data
local AGE_WIDTH = 76 -- what the title leaves free while the actions are hidden
local STAGGER_MS, MAX_STAGGER = tokens.ANIMATION_MS.fast / 3, 8
local SPIN_MS = 2 * tokens.ANIMATION_MS.slow
local CONNECTION_ERRORS: { [string]: boolean } = {
  auth = true,
  forbidden = true,
  secret_missing = true,
  transport = true,
  no_connection = true,
}

local REDRAW_SECONDS, DRAW_SECONDS = 0.004, 0.008 -- after that, a card waits for the next frame
local MARK_FILL = 0.08 -- of a card with an alert
local PUSHED_OPACITY = 0.35 -- a card that will go to the next row

local M = { DRAG_TYPE = "grafana-card" }

local memos: { [Panel]: { [string]: Memo? } } = setmetatable({}, { __mode = "k" }) :: any

-- What a card needs besides its body.
function M.chrome(card: Card): number
  return HEADER + (if card.source.notice then NOTICE else 0) + style.CARD_PADDING
end

-- Does the card draw something that moves by the clock (a skeleton or a spinner)?
function M.isLive(self: Panel, card: Card): boolean
  local state = self.states[card.id]
  return body.isWaiting(state) or (state ~= nil and state.isLoading)
end

local function hoverHandler(self: Panel, id: string, part: string): (string, string) -> ()
  return function(state, _key)
    context.hover(self, id, part, state == "true")
  end
end

local function iconButton(self: Panel, id: string, glyph: string, tooltip: string?, onClick: () -> ()): UiNode
  return ui.button({
    key = glyph,
    glyph = glyph,
    variant = "ghost",
    controlSize = "sm",
    tooltip = tooltip,
    onClick = onClick,
    onHover = hoverHandler(self, id, glyph),
  })
end

local function grip(self: Panel, id: string): UiNode
  return ui.dragSource({
    key = "grip",
    dragType = M.DRAG_TYPE,
    payload = id,
    previewAncestor = 5,
    liftFromLayout = false,
    tooltip = noctalia.tr("card.drag_tip"),
  }, {
    ui.row({
      width = ICON,
      height = ICON,
      align = "center",
      justify = "center",
      onHover = hoverHandler(self, id, "grip"),
    }, {
      ui.glyph({ name = "grip-vertical", color = "on_surface_variant" }),
    }),
  })
end

local function actionRow(self: Panel, card: Card, slot: Slot, opacity: number): UiNode
  local id = card.id

  return ui.row(
    { key = "actions", width = ACTIONS_WIDTH, height = ICON, gap = 0, justify = "end", opacity = opacity },
    {
      if slot.isFree then ui.spacer({ key = "grip" }) else grip(self, id),
      iconButton(self, id, "refresh", noctalia.tr("card.refresh"), function()
        context.send(self, "card.refresh", { id = id })
      end),
    }
  )
end

-- Age of the data, a spinner while it loads, and a warning when what you see is old. An alert matters more than the age.
local function statusParts(state: CardState, alert: types.Alert?): { UiNode }
  local parts: { UiNode } = {}
  local hasFailed = state.status == "error" and state.model ~= nil
  local isOld = state.isStale or hasFailed

  if state.isLoading then
    local turn = noctalia.nowMs() % SPIN_MS / SPIN_MS * 360
    table.insert(
      parts,
      ui.glyph({
        key = "busy",
        name = "loader-2",
        size = style.GLYPH.sm,
        color = "on_surface_variant",
        rotation = turn,
      })
    )
  elseif hasFailed then
    -- With a key of its own, or it keeps the turn of the spinner.
    table.insert(
      parts,
      ui.glyph({ key = "warning", name = "alert-triangle", size = style.GLYPH.sm, color = palette.warning() })
    )
  end

  if alert then
    table.insert(parts, alarm.mark(alert))
  elseif state.fetchedAt and state.model and isOld then
    table.insert(
      parts,
      ui.label({
        text = text.age(state.fetchedAt),
        fontSize = style.TYPE.mini,
        color = palette.warning(),
      })
    )
  end

  return parts
end

local function status(state: CardState?, alert: types.Alert?, opacity: number): UiNode
  local parts: { UiNode } = if state then statusParts(state, alert) else {}
  local hasFailed = state ~= nil and state.status == "error" and not state.isLoading

  return ui.row({
    key = "status",
    width = ACTIONS_WIDTH,
    height = ICON,
    gap = style.SPACE.sm,
    align = "center",
    justify = "end",
    opacity = opacity,
    tooltip = if state and hasFailed then text.errorTitle(state.errorKind) else nil,
  }, parts)
end

local function header(self: Panel, card: Card, slot: Slot, state: CardState?, hover: number): UiNode
  local width = slot.width - style.CARD_PADDING * 2
  -- Arranging has its own buttons.
  local shown = if self.board.isArranging then 0 else hover
  local corner = { status(state, self.marks[card.id], 1 - shown), actionRow(self, card, slot, shown) }

  local taken = if shown > 0 then ACTIONS_WIDTH else style.text(AGE_WIDTH)

  local title = ui.label({
    text = cards.title(card),
    maxWidth = width - taken,
    fontSize = style.TYPE.caption,
    fontWeight = "semibold",
    maxLines = 1,
  })

  return ui.row(
    { key = "header", width = slot.width, height = HEADER, paddingH = style.CARD_PADDING, align = "center" },
    {
      stack.new(width, ICON, {
        ui.row({ key = "title", height = ICON, align = "center" }, { title }),
        stack.at(width - ACTIONS_WIDTH, 0, stack.new(ACTIONS_WIDTH, ICON, corner, "corner")),
      }, "bar"),
    }
  )
end

local function noticeText(notice: types.Notice): string
  local names: { string } = {}

  for _, field in notice.changes or {} do
    table.insert(names, text.optional(`field.{field}`) or field)
  end

  return noctalia.tr(`sync.{notice.kind}`, {
    changes = table.concat(names, ", "),
    reason = text.optional(`reason.{notice.reason or "unknown"}`) or "",
  })
end

local function noticeBar(self: Panel, card: Card, notice: types.Notice, width: number): UiNode
  local function button(label: string, op: string, variant: "primary" | "ghost"): UiNode
    return ui.button({
      key = op,
      text = noctalia.tr(label),
      controlSize = "sm",
      variant = variant,
      onClick = function()
        context.send(self, op, { id = card.id })
      end,
    })
  end

  local children = {
    ui.glyph({ name = "refresh-dot", color = "primary" }),
    ui.label({
      text = noticeText(notice),
      fontSize = style.TYPE.mini,
      flexGrow = 1,
      maxLines = 2,
    }),
  }

  if notice.kind == "pending" then
    table.insert(children, button("sync.ignore", "card.dismiss", "ghost"))
    table.insert(children, button("sync.apply", "card.apply", "primary"))
  else
    if notice.kind == "updated" and card.source.previous then
      table.insert(children, button("sync.undo", "card.undo", "ghost"))
    end

    table.insert(children, button("sync.ok", "card.dismiss", "ghost"))
  end

  return ui.row(
    { key = "notice", width = width, height = NOTICE, paddingH = math.max(0, style.CARD_PADDING - style.SPACE.sm) },
    {
      ui.row({
        flexGrow = 1,
        height = NOTICE - style.SPACE.sm,
        gap = style.SPACE.sm,
        align = "center",
        paddingH = style.SPACE.sm,
        radius = style.radius(style.RADIUS.md),
        fill = "primary/0.1",
      }, children),
    }
  )
end

-- The ways out of an error, here and in the detail of the card.
function M.errorActions(card: Card, state: CardState?, actions: Actions, retry: () -> ()): { body.Action }
  local isConnection = CONNECTION_ERRORS[(if state then state.errorKind else nil) or ""] == true

  return {
    { label = noctalia.tr("card.retry"), glyph = "refresh", run = retry },
    {
      label = noctalia.tr(if isConnection then "card.fix_connection" else "menu.edit"),
      glyph = if isConnection then "plug-connected" else "pencil",
      run = function()
        if isConnection then
          actions.fixConnection(card)
        else
          actions.edit(card)
        end
      end,
    },
  }
end

-- Tells the other time charts where the pointer is.
local function share(self: Panel, card: Card)
  local state = self.states[card.id]
  local model = if state then state.model else nil
  local column = context.cardUi(self, card.id).chart.column

  if model == nil or model.kind ~= "timeseries" then
    return
  end

  self.pointed = if column then { id = card.id, moment = interaction.momentAt(model, column) } else nil
end

local function chartEvents(self: Panel, card: Card, model: types.Model?, actions: Actions): interaction.Events
  local canZoom = model ~= nil and model.kind == "timeseries"

  return interaction.events(context.cardUi(self, card.id).chart, {
    onChange = function()
      share(self, card)
      context.invalidate(self)
    end,
    onEnter = function(isIn)
      context.hover(self, card.id, context.CHART, isIn)
    end,
    canPick = self.look.chartClick == "inspect",
    onPick = function()
      actions.clickChart(card)
    end,
    onZoom = if canZoom and model
      then function(from, to)
        actions.zoom(card, interaction.momentAt(model, from), interaction.momentAt(model, to))
      end
      else nil,
  })
end

-- The moment pointed at in another card, or nil.
local function momentFor(self: Panel, id: string): number?
  local pointed = self.pointed
  return if pointed and pointed.id ~= id then pointed.moment else nil
end

local function bodyOf(self: Panel, card: Card, slot: Slot, state: CardState?, actions: Actions, height: number): UiNode
  local id = card.id

  return body.draw({
    state = state,
    width = slot.width,
    height = height,
    padding = style.CARD_PADDING,
    look = looks.forCard(self.look, card.look),
    chart = context.cardUi(self, id).chart,
    events = chartEvents(self, card, if state then state.model else nil, actions),
    moment = momentFor(self, id),
    tween = context.tween(self, id, math.min(slot.index, MAX_STAGGER) * STAGGER_MS),
    actions = M.errorActions(card, state, actions, function()
      context.send(self, "card.refresh", { id = card.id })
    end),
    isQuiet = slot.isQuiet,
  })
end

-- The card has the outline of the panel itself.
local function outline(self: Panel, id: string, hover: number, glow: number): (string, number)
  if glow > 0.01 then
    return palette.alpha("primary", glow), math.max(style.FOCUS_BORDER, self.outline.width)
  end

  if self.cursor == id then
    return "primary", math.max(style.LINE, self.outline.width)
  end

  local alert = self.marks[id]

  if alert then
    return alarm.color(alert), math.max(style.LINE, self.outline.width)
  end

  if style.hasCardBorders() then
    return self.outline.color, self.outline.width
  end

  return palette.alpha("outline_variant", 0.3 * hover), style.LINE
end

local function frame(self: Panel, card: Card, slot: Slot, actions: Actions, hover: number, glow: number): UiNode
  local state = self.states[card.id]
  local notice = card.source.notice
  local children = { header(self, card, slot, state, hover) }

  if notice then
    table.insert(children, noticeBar(self, card, notice, slot.width))
  end

  local height = slot.height - M.chrome(card)

  table.insert(children, bodyOf(self, card, slot, state, actions, height))

  local alert = self.marks[card.id]
  local color, width = outline(self, card.id, hover, glow)
  local fill = if alert then palette.alpha(alarm.color(alert), MARK_FILL) else style.cardFill()
  local canOpen = self.look.cardOpen ~= "none" and not self.board.isArranging

  if canOpen and not alert and context.isPointed(context.cardUi(self, card.id)) then
    local lit = style.cardLit()
    fill = lit.fill
    color = if self.cursor == card.id or glow > 0.01 then color else lit.border or color
  end

  return ui.column({
    key = "frame",
    width = slot.width,
    height = slot.height,
    gap = 0,
    align = "start",
    radius = style.radius(style.RADIUS.xl),
    fill = fill,
    border = color,
    borderWidth = width,
    onHover = hoverHandler(self, card.id, "frame"),
    onClick = if canOpen
      then function()
        actions.click(card)
      end
      else nil,
  }, children)
end

local function isSame(old: { any }, new: { any }): boolean
  for i, value in new do
    if old[i] ~= value then
      return false
    end
  end

  return true
end

-- Everything the drawing of a card depends on.
local function signatureOf(self: Panel, card: Card, slot: Slot, hover: number, glow: number): { any }
  local state = self.states[card.id]
  local chart = context.cardUi(self, card.id).chart
  local alert = self.marks[card.id]
  local model, moment = if state then state.model else nil, momentFor(self, card.id)
  local ghost = if model and moment and model.kind == "timeseries" then interaction.columnAt(model, moment) else nil

  return {
    card,
    state or false,
    state ~= nil and state.isLoading,
    slot.width,
    slot.height,
    self.board.isArranging,
    slot.index,
    hover,
    context.isPointed(context.cardUi(self, card.id)),
    glow,
    if state then text.age(state.fetchedAt) else "",
    `{chart.column}:{chart.y}:{chart.pin}:{chart.from}:{chart.to}:{chart.focus}:{chart.hint}`,
    chart.sort or false,
    ghost or -1,
    self.look,
    self.outline.color,
    self.outline.width,
    palette.stamp(),
    slot.isQuiet,
    style.stamp(),
    self.cursor == card.id,
    alert or false,
    if alert then text.since(alert.since) else "",
  }
end

-- A frame has 25 ms, and a chart with many lines takes a few. When many cards change at once, those that come late wait
-- for the next frame as they were. One that was never drawn goes before the movement of the others.
local function isLate(self: Panel, hasNode: boolean): boolean
  return os.clock() - self.drawnAt > (if hasNode then REDRAW_SECONDS else DRAW_SECONDS)
end

local function blank(slot: Slot): UiNode
  return ui.column({
    key = "frame",
    width = slot.width,
    height = slot.height,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
  }, {})
end

-- A card whose inputs did not change and that nothing animates keeps its last node.
local function memoized(self: Panel, card: Card, slot: Slot, actions: Actions, hover: number, glow: number): UiNode
  local known = memos[self]

  if known == nil then
    known = {}
    memos[self] = known
  end

  local signature = signatureOf(self, card, slot, hover, glow)
  local isLive = M.isLive(self, card)
  local memo = known[card.id]
  local isStill = not isLive and not motion.isActiveFor(self.animator, `card:{card.id}:`)

  if memo and isStill and isSame(memo.signature, signature) then
    return memo.node
  end

  if isLate(self, memo ~= nil) then
    self.isBehind = true
    return if memo then memo.node else blank(slot)
  end

  local node = frame(self, card, slot, actions, hover, glow)
  known[card.id] = { signature = signature, node = node }

  return node
end

local function enter(self: Panel, id: string, slot: Slot)
  local delay = math.min(slot.index - 1, MAX_STAGGER) * STAGGER_MS
  context.cardUi(self, id).hasEntered = true
  motion.enter(self.animator, `rise:{id}`, style.SPACE.lg, 0, motion.SPATIAL, delay)
  motion.enter(self.animator, `fade:{id}`, 0, 1, motion.EFFECT, delay)
  motion.forget(self.animator, `at:{id}:`)
end

-- Is this the card that makes room for the one being widened?
local function isPushed(self: Panel, slot: Slot): boolean
  local sizing = self.sizing
  local before = slot.row.cards[slot.place - 1]

  return sizing ~= nil and sizing.isPushing and before ~= nil and before.card.id == sizing.id
end

function M.draw(self: Panel, card: Card, slot: Slot, actions: Actions): UiNode
  local id, animator = card.id, self.animator
  local cardUi = context.cardUi(self, id)

  if not cardUi.hasEntered then
    enter(self, id, slot)
  end

  local hover = motion.value(animator, `hover:{id}`, if context.isLit(cardUi) then 1 else 0, motion.FAST_EFFECT)
  local glow = motion.value(animator, `glow:{id}`, 0, motion.SLOW_EFFECT)

  -- When the order changes, a card travels from where it was. Beside an edge being dragged it follows it.
  if self.sizing then
    motion.enter(animator, `at:{id}:x`, slot.x, slot.x, motion.SPATIAL)
    motion.enter(animator, `at:{id}:y`, slot.y, slot.y, motion.SPATIAL)
  end

  -- Out of the rows it stands still, and begins from its place when it is back.
  if slot.isFree then
    motion.forget(animator, `at:{id}:`)
  end

  local x = motion.value(animator, `at:{id}:x`, slot.x, motion.SPATIAL) - slot.x
  local y = motion.value(animator, `at:{id}:y`, slot.y, motion.SPATIAL) - slot.y
  local layers = { memoized(self, card, slot, actions, hover, glow) }

  local edges = if slot.isFree
    then {}
    else resize.layers(self, {
      id = id,
      row = slot.row,
      index = slot.place,
      width = slot.width,
      height = slot.height,
      chrome = M.chrome(card),
      unit = slot.unit,
      gap = style.CARD_GAP,
    }, hover)

  table.move(edges, 1, #edges, #layers + 1, layers)

  return ui.dropZone({
    key = `card-{id}`,
    accepts = { M.DRAG_TYPE },
    radius = style.RADIUS.xl, -- the host puts the corner scale on this one
    value = tostring(slot.index),
    width = slot.width,
    height = slot.height,
    align = "start",
    opacity = motion.value(animator, `fade:{id}`, if isPushed(self, slot) then PUSHED_OPACITY else 1, motion.EFFECT),
    translateX = x,
    translateY = y + motion.value(animator, `rise:{id}`, 0, motion.SPATIAL),
    onDrop = function(payload, value)
      if payload ~= id then
        context.send(self, "layout.move", { id = payload, to = tonumber(value) })
      end
    end,
  }, { stack.new(slot.width, slot.height, layers) })
end

return table.freeze(M)
