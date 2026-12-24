--!strict
-- What every screen of the panel shares. The compact and the expanded panel each run their own copy.

local cmd = require("../lib/cmd.luau")
local keys = require("../lib/keys.luau")
local motion = require("../ui/motion.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

export type CardUi = {
  column: number?, -- under the pointer
  focus: number?, -- picked in the legend
  hovered: { [string]: boolean }, -- parts of the card under the pointer
  hasEntered: boolean,
}

export type Snack = {
  message: string,
  isError: boolean,
  untilMs: number,
  isLeaving: boolean,
  actionLabel: string?,
  action: (() -> ())?,
}

export type Preview = {
  token: number,
  dueAt: number?, -- when to ask, so typing does not send a query per key
  args: any,
  state: types.CardState?,
  isLoading: boolean,
}

export type Panel = {
  menuFor: string?, -- the card whose menu is open
  hoveredCard: string?,
  source: string, -- "panel" or "expanded"
  isExpanded: boolean,
  width: number,
  isOpen: boolean,
  isDirty: boolean, -- draw on the next frame
  view: string,
  shownView: string?,
  config: types.PublishedConfig?,
  status: types.Status?,
  states: { [string]: types.CardState },
  watched: { [string]: boolean },
  queue: cmd.Queue,
  animator: motion.Animator,
  corner: number,
  cards: { [string]: CardUi },
  revealKey: string?,
  revealUntil: number,
  snack: Snack?,
  preview: Preview?,
  revision: number, -- part of the inputs' keys: a new number fills them again
  isConfirming: string?, -- the button that was clicked once and asks again
}

local SNACK_MS, ACTION_SNACK_MS = 5000, 10000
local PREVIEW_DELAY_MS = 450
local PADDING = 40
local REVEAL_MS = 2500

local M = { GUTTER = 12 }

function M.new(source: string, isExpanded: boolean, width: number): Panel
  return {
    source = source,
    isExpanded = isExpanded,
    width = width - PADDING,
    isOpen = false,
    isDirty = false,
    view = "grid",
    config = noctalia.state.get(keys.CONFIG),
    status = noctalia.state.get(keys.STATUS),
    states = {},
    watched = {},
    queue = cmd.new(source),
    animator = motion.new(),
    corner = 1,
    cards = {},
    revealUntil = 0,
    revision = 0,
  }
end

-- Asks for one draw on the next frame, however many things changed.
function M.invalidate(self: Panel)
  if not self.isOpen or self.isDirty then
    return
  end

  self.isDirty = true
  panel.setNeedsFrameTick(true)
end

-- The width a screen can use, clear of the scroll bar.
function M.contentWidth(self: Panel): number
  return self.width - M.GUTTER
end

function M.radius(self: Panel, corner: number): number
  return style.radius(corner, self.corner)
end

function M.go(self: Panel, view: string)
  self.view = view
  self.isConfirming = nil
  self.preview = nil
  self.revision += 1
  M.invalidate(self)
end

function M.cardUi(self: Panel, id: string): CardUi
  local known = self.cards[id]

  if known then
    return known
  end

  local created: CardUi = { hovered = {}, hasEntered = false }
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

-- Scrolls to a card. The cards above it may still change height, so it holds for a moment.
function M.reveal(self: Panel, id: string)
  self.revealKey = `card-{id}`
  self.revealUntil = noctalia.nowMs() + REVEAL_MS
  motion.enter(self.animator, `glow:{id}`, 1, 0, motion.SLOW_EFFECT, 500)
  M.invalidate(self)
end

-- Animated values for the body of one card. What is seen for the first time grows from zero.
function M.tween(self: Panel, id: string, delayMs: number): (string, number, motion.Spec) -> number
  return function(key, target, spec)
    local name = `card:{id}:{key}`

    if motion.has(self.animator, name) then
      return motion.value(self.animator, name, target, spec)
    end

    return motion.enter(self.animator, name, 0, target, spec, delayMs)
  end
end

-- ── Messages ────────────────────────────────────────────────────────────────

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

-- Sends a request; a failure becomes a message unless `onReply` handles it.
function M.send(self: Panel, op: string, args: any?, onReply: ((types.Reply) -> ())?)
  self.queue.send(op, args, function(reply)
    if onReply then
      onReply(reply)
    elseif not reply.ok then
      M.say(self, text.replyError(reply), true)
    end

    M.invalidate(self)
  end)
end

-- Click once to arm, again to run.
function M.confirm(self: Panel, key: string, run: () -> ())
  if self.isConfirming == key then
    self.isConfirming = nil
    run()
  else
    self.isConfirming = key
  end

  M.invalidate(self)
end

-- ── Preview of unsaved changes ──────────────────────────────────────────────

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
        { status = "error", loading = false, stale = false, errorKind = reply.error, error = reply.message }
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
