--!strict
-- The panel: which screen shows, how it moves in, and what the host's callbacks do.

local add = require("./add.luau")
local cardlib = require("../lib/card.luau")
local cardView = require("./card.luau")
local chrome = require("./chrome.luau")
local connections = require("./connections.luau")
local context = require("./context.luau")
local detail = require("./detail.luau")
local edit = require("./edit.luau")
local footer = require("./footer.luau")
local grid = require("./grid.luau")
local keys = require("../lib/keys.luau")
local modelText = require("../ui/text.luau")
local motion = require("../ui/motion.luau")
local style = require("../ui/style.luau")
local types = require("../lib/types.luau")
local urlparse = require("../lib/urlparse.luau")

type Panel = context.Panel
type Card = types.Card

export type App = {
  open: (context: any) -> (),
  close: () -> (),
  frame: (deltaMs: number) -> (),
  second: () -> (),
  ipc: (event: string, payload: string) -> (),
  cardMenu: (action: string, id: string) -> (),
}

local HEARTBEAT_SECONDS = 30
local AGE_SECONDS = 15
local FOCUS_MAX_AGE_MS = 5000
local SLIDE = 28
local MAX_COLUMNS = 4
local FORM_HEIGHT = 834
-- How deep each screen is: going deeper slides from the right, coming back from the left.
local DEPTH: { [string]: number } = { grid = 0, detail = 1, connections = 1, add = 1, edit = 2, connection = 2 }

local M = {}

local function findUrl(self: Panel, card: Card): string?
  local source = card.source
  local connection = context.findConnection(self, card.connection)
  local uid = source.uid

  if uid == nil or not cardlib.isImport(card) then
    return nil
  end

  local range: types.Range = card.range or ({} :: types.Range)
  local base = source.base or (if connection then connection.url else nil)

  if base == nil then
    return nil
  end

  return urlparse.build({
    base = base,
    uid = uid,
    slug = source.slug,
    panelId = source.panelId,
    from = range.from,
    to = range.to,
    vars = card.vars,
  })
end

local function openLink(self: Panel, card: Card)
  local url = findUrl(self, card)

  if url and string.match(url, "^https?://") then
    noctalia.runAsync({ "xdg-open", url })
    panel.close()
  end
end

local function deleteCard(self: Panel, id: string)
  context.send(self, "card.delete", { id = id })

  context.say(self, noctalia.tr("card.deleted"), false, noctalia.tr("sync.undo"), function()
    context.send(self, "card.restore", { id = id }, function(reply)
      if reply.ok then
        context.reveal(self, id)
        context.say(self, noctalia.tr("card.restored"))
      else
        context.say(self, modelText.replyError(reply), true)
      end
    end)
  end)
end

local function syncCard(self: Panel, id: string)
  context.send(self, "card.syncNow", { id = id }, function(reply)
    if reply.ok then
      context.say(self, noctalia.tr(if reply.changed > 0 then "sync.done_changed" else "sync.done_same"))
    else
      context.say(self, modelText.replyError(reply), true)
    end
  end)
end

local function headlineOf(state: types.CardState?): string?
  local model = if state then state.model else nil

  if model == nil then
    return nil
  end

  local first = if model.items then model.items[1] else nil
  local series = if model.series then model.series[1] else nil
  local value = if first then first.value elseif series then series.last else nil

  return if value then modelText.value(value, model.unit, model.decimals) else nil
end

local function copyValue(self: Panel, card: Card)
  local value = headlineOf(self.states[card.id])

  if value and noctalia.copyToClipboard(value, "text/plain") then
    context.say(self, noctalia.tr("card.copied", { value = value }))
  end
end

local function menuActions(self: Panel): { [string]: (card: Card) -> () }
  return {
    edit = function(card)
      edit.open(self, card)
    end,
    refresh = function(card)
      context.send(self, "card.refresh", { id = card.id })
    end,
    sync = function(card)
      syncCard(self, card.id)
    end,
    open = function(card)
      openLink(self, card)
    end,
    copy = function(card)
      copyValue(self, card)
    end,
    duplicate = function(card)
      context.send(self, "card.duplicate", { id = card.id }, function(reply)
        if reply.ok then
          context.reveal(self, reply.cards[1])
        end
      end)
    end,
    delete = function(card)
      deleteCard(self, card.id)
    end,
  }
end

local function menuItem(id: string, isEnabled: boolean?): PanelContextMenuItem
  local item: PanelContextMenuAction = { id = id, label = noctalia.tr(`menu.{id}`), enabled = isEnabled ~= false }
  return item
end

local function openMenu(self: Panel, card: Card): boolean
  local isImport = cardlib.isImport(card)
  local separator: PanelContextMenuSeparator = { kind = "separator" }

  return panel.openContextMenu({
    items = {
      menuItem("edit"),
      menuItem("refresh"),
      menuItem("copy", headlineOf(self.states[card.id]) ~= nil),
      separator,
      menuItem("open", isImport),
      menuItem("sync", isImport),
      separator,
      menuItem("duplicate"),
      menuItem("delete"),
    },
    onActivate = "onCardMenu",
    context = card.id,
  })
end

local function cardActions(self: Panel): cardView.Actions
  return {
    open = function(card)
      detail.open(self, card)
    end,
    edit = function(card)
      edit.open(self, card)
    end,
    fixConnection = function(card)
      connections.edit(self, context.findConnection(self, card.connection), "grid")
    end,
    menu = function(card)
      return openMenu(self, card)
    end,
  }
end

-- ── Drawing ─────────────────────────────────────────────────────────────────

type Screen = { title: (() -> string)?, draw: () -> UiNode, back: (() -> ())? }

local function drawGrid(self: Panel, actions: cardView.Actions): UiNode
  local isRevealing = noctalia.nowMs() < self.revealUntil
  return ui.scroll({
    key = "grid",
    flexGrow = 1,
    gap = 12,
    revealKey = if isRevealing then self.revealKey else nil,
  }, grid.draw(self, actions))
end

local function translated(key: string): () -> string
  return function()
    return noctalia.tr(key)
  end
end

local function formScreens(self: Panel): { [string]: Screen }
  return {
    connections = {
      title = translated("conn.title"),
      draw = function()
        return connections.drawList(self)
      end,
    },
    connection = {
      title = function()
        return connections.title(self)
      end,
      draw = function()
        return connections.drawForm(self)
      end,
      back = function()
        footer.leave(self, connections.isDirty(self), connections.returnTo(self))
      end,
    },
    add = {
      title = translated("add.title"),
      draw = function()
        return add.draw(self)
      end,
    },
    edit = {
      title = translated("edit.title_h"),
      draw = function()
        return edit.draw(self, function(id)
          deleteCard(self, id)
        end)
      end,
      back = function()
        footer.leave(self, edit.isDirty(self), "grid")
      end,
    },
  }
end

local function screens(self: Panel): { [string]: Screen }
  local actions = cardActions(self)
  local known = formScreens(self)

  known.grid = {
    draw = function()
      return drawGrid(self, actions)
    end,
  }

  known.detail = {
    title = function()
      local card = detail.card(self)
      return if card then card.source.dashboardTitle or cardlib.title(card) else ""
    end,
    draw = function()
      return detail.draw(self, actions.edit, function(card)
        openLink(self, card)
      end)
    end,
  }

  return known
end

local function homeOf(self: Panel): chrome.Home
  local columns = grid.columns(self)

  return {
    columns = columns,
    cycleColumns = function()
      context.send(self, "layout.columns", { columns = columns % MAX_COLUMNS + 1, isWide = self.isExpanded })
    end,
    toggleSize = function()
      noctalia.togglePanel(if self.isExpanded then keys.PANEL_ID else keys.EXPANDED_ID)
    end,
  }
end

-- The new screen fades in while it slides from the side it is on.
local function enterScreen(self: Panel)
  local from = self.shownView
  self.shownView = self.view

  if from == nil or from == self.view then
    return
  end

  local isDeeper = (DEPTH[self.view] or 0) >= (DEPTH[from] or 0)
  motion.enter(self.animator, "view:x", if isDeeper then SLIDE else -SLIDE, 0, motion.SPATIAL)
  motion.enter(self.animator, "view:fade", 0, 1, motion.EFFECT)
end

local function draw(self: Panel, known: { [string]: Screen })
  self.isDirty = false
  local screen = known[self.view] or known.grid
  local content = screen.draw()
  -- A screen whose card is gone sends the panel back to the grid.
  screen = known[self.view] or known.grid
  enterScreen(self)

  local back = screen.back or function()
    context.go(self, "grid")
  end

  local title = if screen.title then screen.title() else nil
  local children = { chrome.header(self, title, back, homeOf(self)) }
  local warning = chrome.warning(self)

  if warning then
    table.insert(children, warning)
  end

  table.insert(
    children,
    ui.column({
      key = `view:{self.view}`,
      width = self.width,
      flexGrow = 1,
      align = "stretch",
      opacity = motion.value(self.animator, "view:fade", 1, motion.EFFECT),
      translateX = motion.value(self.animator, "view:x", 0, motion.SPATIAL),
    }, { content })
  )
  local snack = chrome.snack(self)

  if snack then
    table.insert(children, snack)
  end

  -- Forms keep one height, so the panel does not jump from one tab to the next.
  local minHeight = if self.view == "grid" then nil else FORM_HEIGHT
  panel.render(
    ui.column(
      { width = self.width, minHeight = minHeight, flexGrow = 1, gap = style.SPACE.md, align = "stretch" },
      children
    )
  )
end

-- ── Life of the panel ───────────────────────────────────────────────────────

local function heartbeat(self: Panel)
  local ids: { string } = {}

  for _, card in if self.isOpen and self.config then self.config.cards else {} do
    table.insert(ids, card.id)
  end

  local beat = { id = self.source, open = self.isOpen, cards = ids, t = noctalia.nowMs() }
  noctalia.state.set(keys.HEARTBEAT, beat)
end

local function watchCards(self: Panel)
  for _, card in if self.config then self.config.cards else {} do
    local id = card.id

    if self.watched[id] then
      continue
    end

    self.watched[id] = true
    self.states[id] = noctalia.state.get(keys.CARD_PREFIX .. id)

    noctalia.state.watch(keys.CARD_PREFIX .. id, function(state)
      self.states[id] = state
      context.invalidate(self)
    end)
  end
end

-- A widget or the launcher asks for a card, maybe a moment before the panel opens.
local function takeFocus(self: Panel, request: any)
  if type(request) ~= "table" or noctalia.nowMs() - (tonumber(request.t) or 0) > FOCUS_MAX_AGE_MS then
    return
  end

  local card = context.findCard(self, request.id)

  if card == nil then
    return
  end

  noctalia.state.set(keys.FOCUS, nil)

  if request.edit then
    edit.open(self, card)
  else
    context.go(self, "grid")
    context.reveal(self, card.id)
  end
end

local function isMoving(self: Panel): boolean
  local isLive = self.view == "grid" and grid.isLive(self)
  local isSkeleton = self.preview ~= nil and self.preview.isLoading

  return motion.isActive(self.animator) or isLive or isSkeleton
end

local function openCallback(self: Panel, known: { [string]: Screen }): (any) -> ()
  return function(argument)
    self.isOpen = true
    self.shownView = nil
    self.corner = style.cornerScale()
    motion.readShell(self.animator)
    motion.forget(self.animator, "")

    for _, cardUi in self.cards do
      cardUi.hasEntered, cardUi.hovered, cardUi.column = false, {}, nil
    end

    watchCards(self)
    local asked = if type(argument) == "string" and argument ~= "" then { id = argument, t = noctalia.nowMs() } else nil
    takeFocus(self, asked or noctalia.state.get(keys.FOCUS))
    panel.setWantsSecondTicks(true)
    heartbeat(self)
    draw(self, known)
    panel.setNeedsFrameTick(true)
  end
end

local function ipcCallback(self: Panel): (string, string) -> ()
  local handlers: { [string]: (string) -> () } = {
    view = function(payload)
      local view: string = string.match(payload, "^%w+") or ""
      local tab: string = string.match(payload, ":(%w+)$") or ""

      if DEPTH[view] then
        context.go(self, view)
      end

      if view == "add" and tab ~= "" then
        add.setTab(self, tab)
      end
    end,
    edit = function(payload)
      local card = cardlib.resolve(self.config, payload)

      if card then
        edit.open(self, card)
      end
    end,
    detail = function(payload)
      local card = cardlib.resolve(self.config, payload)

      if card then
        detail.open(self, card)
      end
    end,
    focus = function(payload)
      takeFocus(self, { id = payload, t = noctalia.nowMs() })
    end,
    import = function(payload)
      add.importLink(self, payload)
    end,
  }

  return function(event, payload)
    local handler = handlers[event]

    if handler then
      handler(payload)
    end
  end
end

local function watchService(self: Panel)
  noctalia.state.watch(keys.CONFIG, function(config)
    self.config = config
    watchCards(self)
    context.invalidate(self)
  end)

  noctalia.state.watch(keys.STATUS, function(status)
    self.status = status
    context.invalidate(self)
  end)

  noctalia.state.watch(keys.PREVIEW, function(value)
    context.receivePreview(self, value)
  end)

  noctalia.state.watch(keys.FOCUS, function(request)
    if self.isOpen then
      takeFocus(self, request)
    end
  end)
end

local function close(self: Panel)
  self.isOpen, self.isDirty = false, false
  panel.setWantsSecondTicks(false)
  panel.setNeedsFrameTick(false)
  heartbeat(self)
end

-- One frame: move the springs, draw if something changed, and stop asking for frames once still.
local function frame(self: Panel, known: { [string]: Screen }, deltaMs: number)
  if not self.isOpen then
    return
  end

  local wasMoving = motion.tick(self.animator, deltaMs)
  local isWaiting = context.tickPreview(self)

  if self.isDirty or wasMoving or isMoving(self) then
    draw(self, known)
  end

  if not (self.isDirty or isWaiting or isMoving(self)) then
    panel.setNeedsFrameTick(false)
  end
end

local function second(self: Panel, count: number)
  if not self.isOpen then
    return
  end

  if count % HEARTBEAT_SECONDS == 0 then
    heartbeat(self)
  end

  local snack = self.snack

  if snack and noctalia.nowMs() > snack.untilMs then
    snack.isLeaving = true
  end

  if snack or count % AGE_SECONDS == 0 then
    context.invalidate(self)
  end
end

function M.new(source: string, isExpanded: boolean, width: number): App
  local self = context.new(source, isExpanded, width)
  local known = screens(self)
  local actions = menuActions(self)
  local seconds = 0
  watchService(self)

  return {
    open = openCallback(self, known),
    close = function()
      close(self)
    end,
    frame = function(deltaMs)
      frame(self, known, deltaMs)
    end,
    second = function()
      seconds += 1
      second(self, seconds)
    end,
    ipc = ipcCallback(self),
    cardMenu = function(action, id)
      local card = context.findCard(self, id)
      local run = actions[action]

      if card and run then
        run(card)
      end
    end,
  }
end

return table.freeze(M)
