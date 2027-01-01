--!strict
-- What every screen of the panel shares. The compact and the expanded panel each run their own copy.

local alertlib = require("../lib/alerts.luau")
local bento = require("../shared/bento.luau")
local board = require("../shared/board.luau")
local cardstates = require("../lib/cardstates.luau")
local clicks = require("../shared/clicks.luau")
local cmd = require("../lib/cmd.luau")
local interaction = require("../lib/interaction.luau")
local keys = require("../lib/keys.luau")
local layout = require("../lib/layout.luau")
local looks = require("../lib/look.luau")
local motion = require("../shared/motion.luau")
local screen = require("../shared/screen.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local types = require("../lib/types.luau")

export type Source = "panel" | "expanded" | "compact"

-- An edge being dragged, until the service saved the result.
export type Sizing = {
  id: string,
  isWidth: boolean,
  row: layout.Row, -- as it was when the edge was grabbed
  offset: number, -- from the edge to the pointer
  draft: layout.Draft,
  final: layout.Draft,
  isPushing: boolean,
}

export type Panel = {
  board: board.Board,
  cursor: string?, -- the card that the arrows chose
  clicks: clicks.Clicks,
  places: bento.Places, -- of the cards as they were last drawn
  hoveredCard: string?,
  source: Source,
  isExpanded: boolean,
  fullWidth: number, -- as in plugin.toml, without the padding
  width: number, -- what the screen has room for
  isOpen: boolean,
  isDirty: boolean,
  drawnAt: number, -- when the current frame began, by os.clock
  isBehind: boolean, -- it left cards for the next one -- draw on the next frame
  view: string,
  shownView: string?,
  config: types.PublishedConfig?,
  status: types.Status?,
  alerts: types.Alerts?,
  marks: { [string]: types.Alert? }, -- by the card that shows what the alert watches
  alertId: string?, -- chosen in the page of alerts
  followed: cardstates.CardStates,
  states: { [string]: types.CardState? }, -- of `followed`
  queue: cmd.Queue,
  animator: motion.Animator,
  cards: { [string]: CardUi? },
  look: looks.Look,
  outline: Outline,
  maxHeight: number, -- of the content, before it scrolls
  isScrolling: boolean,
  sizing: Sizing?,
  edgesRestUntil: number, -- when the edges of the cards hear the pointer again, or 0
  pointed: { id: string, moment: number }?, -- where the pointer is, for the other time charts
  revealKey: string?,
  revealUntil: number,
  snack: Snack?,
  preview: Preview?,
  revision: number, -- part of the inputs' keys: a new number fills them again
  confirming: string?, -- the button that was clicked once and asks again
}

type CardUi = {
  chart: interaction.State,
  hovered: { [string]: boolean? }, -- parts of the card under the pointer
  leftAt: number, -- when the pointer left the card
  hasEntered: boolean,
  hasRevealed: boolean, -- its chart was already seen being drawn
}

type Outline = { color: string, width: number }

export type Snack = {
  message: string,
  isError: boolean,
  untilMs: number,
  isLeaving: boolean,
  actionLabel: string?,
  action: (() -> ())?,
}

type Preview = {
  token: number,
  dueAt: number?, -- when to ask, so typing does not send a query per key
  args: any,
  state: types.CardState?,
  isLoading: boolean,
}

local SNACK_MS, ACTION_SNACK_MS = 5000, 10000
local PREVIEW_DELAY_MS = 450
local PADDING = 2 * tokens.PANEL_PADDING -- the host's own, on both sides
local REVEAL_MS = 2500
local CROSSING_MS = 100 -- from one part of a card to the next
local LINGER_MS = 700 -- the edges of a card hide its hover, so it stays lit for a moment
local FALLBACK_HEIGHT = 1080 -- until the settings are read

local REVEAL, CHART = "reveal", "chart"

local M = { CHART = CHART }

-- Asks for one draw on the next frame, however many things changed.
function M.invalidate(self: Panel)
  if not self.isOpen or self.isDirty then
    return
  end

  self.isDirty = true
  panel.setNeedsFrameTick(true)
end

local function isSameLook(a: any, b: any): boolean
  for field, value in a do
    if b[field] ~= value then
      return false
    end
  end

  return true
end

-- Reads the settings again. Drawings are kept by the look they used, so an equal one is not replaced.
function M.readLook(self: Panel)
  local look = looks.read()

  if not isSameLook(self.look, look) then
    self.look = look
    M.invalidate(self)
  end

  style.follow()

  local color = tostring(noctalia.getSetting("shell.panel.border_color") or "")

  self.outline = {
    color = if color ~= "" then color else "outline_variant",
    width = tonumber(noctalia.getSetting("shell.panel.border_width")) or style.LINE,
  }

  local room = screen.room(style.uiScale())
  self.maxHeight = room.height - PADDING
  self.width = math.min(self.fullWidth, room.width - PADDING)
end

-- The compact panel has no room for the other screens: the dashboard shows them.
function M.go(self: Panel, view: string)
  if self.source == "compact" and view ~= "grid" then
    noctalia.togglePanel(keys.PANEL_ID)
    return
  end

  self.view = view
  self.confirming = nil
  self.preview = nil
  self.revision += 1
  M.invalidate(self)
end

function M.cardUi(self: Panel, id: string): CardUi
  local known = self.cards[id]

  if known then
    return known
  end

  local created: CardUi =
    { chart = interaction.new(), hovered = {}, leftAt = 0, hasEntered = false, hasRevealed = false }
  self.cards[id] = created

  return created
end

function M.findCard(self: Panel, id: string?): types.Card?
  for _, card in if self.config then self.config.cards else {} do
    if card.id == id then
      return card
    end
  end

  return nil
end

function M.findConnection(self: Panel, id: string?): types.Connection?
  for _, connection in if self.config then self.config.connections else {} do
    if connection.id == id then
      return connection
    end
  end

  return nil
end

-- Call when the alerts or the cards change.
function M.mark(self: Panel)
  self.marks = alertlib.byCard(self.alerts, if self.config then self.config.cards else {})
end

function M.openUrl(url: string)
  if string.match(url, "^https?://") then
    noctalia.runAsync({ "xdg-open", url })
    panel.close()
  end
end

-- Scrolls to a card. The cards above it may still change height, so it holds for a moment.
function M.scrollTo(self: Panel, id: string)
  self.revealKey = `card-{id}`
  self.revealUntil = noctalia.nowMs() + REVEAL_MS
  M.invalidate(self)
end

function M.reveal(self: Panel, id: string)
  M.scrollTo(self, id)
  motion.enter(self.animator, `glow:{id}`, 1, 0, motion.SLOW_EFFECT, 500)
  M.invalidate(self)
end

-- Animated values for the body of one card. Its chart is drawn from the left once; numbers move only
-- when they change, because one counting up from zero shows values that were never true.
function M.tween(self: Panel, id: string, delayMs: number): (string, number, motion.Spec) -> number
  local cardUi = M.cardUi(self, id)

  return function(key, target, spec)
    local name = `card:{id}:{key}`

    if key ~= REVEAL or cardUi.hasRevealed or motion.has(self.animator, name) then
      return motion.value(self.animator, name, target, spec)
    end

    cardUi.hasRevealed = true

    return motion.enter(self.animator, name, 0, target, spec, delayMs)
  end
end

function M.isLit(cardUi: CardUi): boolean
  return next(cardUi.hovered) ~= nil or noctalia.nowMs() - cardUi.leftAt < LINGER_MS
end

-- Shorter than `isLit`, which also keeps the actions in reach: two cards would look chosen at once.
function M.isPointed(cardUi: CardUi): boolean
  return next(cardUi.hovered) ~= nil or noctalia.nowMs() - cardUi.leftAt < CROSSING_MS
end

function M.isLingering(self: Panel): boolean
  local cardUi = if self.hoveredCard then self.cards[self.hoveredCard] else nil
  return cardUi ~= nil and next(cardUi.hovered) == nil and M.isLit(cardUi)
end

-- A card that moves away from under the pointer is never told that the pointer left.
local function leaveOthers(self: Panel, id: string)
  local before = self.hoveredCard
  self.hoveredCard = id

  if before and before ~= id then
    local cardUi = M.cardUi(self, before)
    table.clear(cardUi.hovered)
    cardUi.leftAt = 0
    interaction.leave(cardUi.chart)
  end
end

-- Only the innermost node hears the pointer, so each part of a card reports for itself.
function M.hover(self: Panel, id: string, part: string, isIn: boolean)
  local cardUi = M.cardUi(self, id)
  local hovered = cardUi.hovered

  if (hovered[part] == true) == isIn then
    return
  end

  hovered[part] = if isIn then true else nil

  if isIn then
    leaveOthers(self, id)
  elseif next(hovered) == nil then
    cardUi.leftAt = noctalia.nowMs()
  end

  -- The chart can miss its own leave when it is drawn again at that moment.
  if part ~= CHART and hovered[CHART] == nil then
    interaction.leave(cardUi.chart)
    self.pointed = nil
  end

  M.invalidate(self)
end

function M.say(self: Panel, message: string, isError: boolean?, actionLabel: string?, action: (() -> ())?)
  local wasShown = self.snack ~= nil
  self.snack = {
    message = message,
    isError = isError == true,
    untilMs = noctalia.nowMs() + (if action then ACTION_SNACK_MS else SNACK_MS),
    isLeaving = false,
    actionLabel = actionLabel,
    action = action,
  }

  if not wasShown then
    motion.enter(self.animator, "snack", 0, 1, motion.FAST_SPATIAL)
  end

  M.invalidate(self)
end

function M.sayFailure(self: Panel, reply: types.Reply)
  M.say(self, text.replyError(reply), true)
end

-- Sends a request; a failure becomes a message unless `onReply` handles it.
function M.send(self: Panel, op: string, args: any?, onReply: ((types.Reply) -> ())?)
  self.queue.send(op, args, function(reply)
    if onReply then
      onReply(reply)
    elseif not reply.ok then
      M.sayFailure(self, reply)
    end

    M.invalidate(self)
  end)
end

local function savePlaces(self: Panel, places: bento.Places, onSaved: () -> ())
  M.send(self, "layout.arrange", { places = places, isWide = self.isExpanded }, function(reply)
    onSaved()

    if not reply.ok then
      M.sayFailure(self, reply)
    end
  end)
end

function M.new(source: Source, isExpanded: boolean, width: number): Panel
  local animator = motion.new()
  local self: Panel

  local arranged = board.new(animator, function()
    M.invalidate(self)
  end, function(places, onSaved)
    savePlaces(self, places, onSaved)
  end)

  local followed = cardstates.new(function()
    M.invalidate(self)
  end)

  self = {
    board = arranged,
    clicks = clicks.new(),
    places = {},
    source = source,
    isExpanded = isExpanded,
    fullWidth = width - PADDING,
    width = width - PADDING,
    isOpen = false,
    isDirty = false,
    drawnAt = 0,
    isBehind = false,
    view = "grid",
    config = noctalia.state.get(keys.CONFIG),
    status = noctalia.state.get(keys.STATUS),
    alerts = noctalia.state.get(keys.ALERTS),
    marks = {},
    followed = followed,
    states = followed.byId,
    queue = cmd.new(source),
    animator = animator,
    cards = {},
    look = looks.read(),
    outline = { color = "outline_variant", width = style.LINE },
    maxHeight = FALLBACK_HEIGHT,
    isScrolling = false,
    edgesRestUntil = 0,
    revealUntil = 0,
    revision = 0,
  }

  return self
end

-- Click once to arm, again to run.
function M.confirm(self: Panel, key: string, run: () -> ())
  if self.confirming == key then
    self.confirming = nil
    run()
  else
    self.confirming = key
  end

  M.invalidate(self)
end

function M.requestPreview(self: Panel, args: any, isImmediate: boolean?)
  local old = self.preview
  self.preview = {
    token = noctalia.nowMs() + (if old then 1 else 0),
    dueAt = noctalia.nowMs() + (if isImmediate then 0 else PREVIEW_DELAY_MS),
    args = args,
    state = if old then old.state else nil,
    isLoading = true,
  }
  M.invalidate(self)
end

-- Sends the preview once typing pauses. Returns true while it waits.
function M.tickPreview(self: Panel): boolean
  local preview = self.preview
  local dueAt = if preview then preview.dueAt else nil

  if preview == nil or dueAt == nil then
    return false
  end

  if noctalia.nowMs() < dueAt then
    return true
  end

  preview.dueAt = nil
  local args = table.clone(preview.args)
  args.token = preview.token

  self.queue.send("card.preview", args, function(reply)
    if not reply.ok and self.preview == preview then
      local state: types.CardState =
        { status = "error", isLoading = false, isStale = false, errorKind = reply.error, error = reply.message }
      preview.state, preview.isLoading = state, false
      M.invalidate(self)
    end
  end)

  return false
end

function M.receivePreview(self: Panel, value: any)
  local preview = self.preview

  if preview and type(value) == "table" and value.token == preview.token then
    preview.state, preview.isLoading = value.state, false
    M.invalidate(self)
  end
end

return table.freeze(M)
