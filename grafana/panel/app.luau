--!strict
-- The panel: which screen shows, how it moves in, and what the host's callbacks do.

local add = require("./add.luau")
local alerts = require("./alerts.luau")
local cardView = require("./card.luau")
local cardlib = require("../lib/card.luau")
local cardstates = require("../lib/cardstates.luau")
local chrome = require("./chrome.luau")
local clicks = require("../shared/clicks.luau")
local connections = require("./connections.luau")
local context = require("./context.luau")
local detail = require("./detail.luau")
local edit = require("./edit.luau")
local footer = require("./footer.luau")
local grid = require("./grid.luau")
local interaction = require("../lib/interaction.luau")
local keyboard = require("./keyboard.luau")
local keys = require("../lib/keys.luau")
local kit = require("../ui/kit.luau")
local lit = require("../shared/lit.luau")
local looks = require("../lib/look.luau")
local motion = require("../shared/motion.luau")
local options = require("./options.luau")
local palette = require("../ui/palette.luau")
local resize = require("./resize.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local types = require("../lib/types.luau")
local urlparse = require("../lib/urlparse.luau")

type Panel = context.Panel
type Card = types.Card

export type App = {
  open: (context: any) -> (),
  close: () -> (),
  configure: () -> (), -- the settings of the shell or of the plugin changed
  frame: (deltaMs: number) -> (),
  second: () -> (),
  ipc: (event: string, payload: string) -> (),
  key: (chord: string) -> (),
}

type Screen = { title: (() -> string)?, draw: () -> UiNode, back: (() -> ())? }

local HEARTBEAT_SECONDS = 30
local AGE_SECONDS = 15
local FOCUS_MAX_AGE_MS = 5000
local SLIDE = 2 * style.SPACE.lg
-- Forms keep one height, so the panel does not jump from one tab to the next. A long one scrolls.
local FORM_HEIGHT = 780
local FREE: { [string]: boolean? } = { grid = true, detail = true, options = true, alerts = true } -- as tall as what they show
-- How deep each screen is: going deeper slides from the right, coming back from the left.
local DEPTH: { [string]: number? } = {
  grid = 0,
  detail = 1,
  alerts = 1,
  options = 1,
  add = 1,
  connections = 2,
  edit = 2,
  connection = 3,
}
-- These begin with a scroll, which brings a margin of its own.
local SCROLLS: { [string]: boolean? } = { grid = true, connections = true }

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

  if url then
    context.openUrl(url)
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
        context.sayFailure(self, reply)
      end
    end)
  end)
end

local function syncCard(self: Panel, card: Card)
  context.send(self, "card.syncNow", { id = card.id }, function(reply)
    if reply.ok then
      context.say(self, noctalia.tr(if reply.changed > 0 then "sync.done_changed" else "sync.done_same"))
    else
      context.sayFailure(self, reply)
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

  return if value then text.value(value, model.unit, model.decimals) else nil
end

local function copyValue(self: Panel, card: Card)
  local value = headlineOf(self.states[card.id])

  if value and noctalia.copyToClipboard(value, "text/plain") then
    context.say(self, noctalia.tr("card.copied", { value = value }))
  end
end

local function duplicate(self: Panel, card: Card)
  context.send(self, "card.duplicate", { id = card.id }, function(reply)
    if reply.ok then
      context.reveal(self, reply.cards[1])
    else
      context.sayFailure(self, reply)
    end
  end)
end

-- The compact panel leaves what needs room to the dashboard.
local function handOver(card: Card, isEditing: boolean)
  noctalia.state.set(keys.FOCUS, { id = card.id, edit = isEditing, detail = not isEditing, t = noctalia.nowMs() })
  noctalia.togglePanel(keys.PANEL_ID)
end

local function cardActions(self: Panel): cardView.Actions
  local isCompact = self.source == "compact"

  local function open(card: Card)
    if isCompact then
      handOver(card, false)
    else
      detail.open(self, card)
    end
  end

  return {
    open = open,
    click = function(card)
      local isDouble = clicks.isDouble(self.clicks, card.id, noctalia.nowMs())
      local gesture = self.look.cardOpen

      -- A value of the compact panel is a link to the dashboard.
      if isCompact or gesture == "single" or (isDouble and gesture == "double") then
        open(card)
      end
    end,
    clickChart = function(card)
      local isDouble = clicks.isDouble(self.clicks, card.id, noctalia.nowMs())

      if isCompact or (isDouble and self.look.cardOpen ~= "none") then
        open(card)
      end
    end,
    edit = function(card)
      if isCompact then
        handOver(card, true)
      else
        edit.open(self, card)
      end
    end,
    delete = function(card)
      deleteCard(self, card.id)
    end,
    fixConnection = function(card)
      connections.edit(self, context.findConnection(self, card.connection), "grid")
    end,
    zoom = function(card, from, to)
      if isCompact then
        handOver(card, false)
      else
        detail.openRange(self, card, from, to)
      end
    end,
  }
end

local function headerGap(self: Panel): number
  local hasPills = self.view == "grid" and alerts.firing(self) > 0
  local isScrollNext = SCROLLS[self.view] and not hasPills and chrome.warning(self) == nil
  return if isScrollNext then style.SPACE.md - tokens.SCROLL_INSET.y else style.SPACE.md
end

-- What the header, a warning and a message leave for the grid.
local function gridRoom(self: Panel): number
  local header = if self.source == "compact" then 0 else chrome.height() + headerGap(self)
  local taken = header + grid.END_HEIGHT + 2 * tokens.SCROLL_INSET.y

  if chrome.warning(self) then
    taken += kit.BANNER_HEIGHT + style.SPACE.md
  end

  if alerts.firing(self) > 0 then
    taken += alerts.pillsHeight(self) + style.CARD_GAP
  end

  if self.source == "compact" and self.snack then
    taken += kit.BANNER_HEIGHT + style.SPACE.md
  end

  return self.maxHeight - taken
end

local function pageRoom(self: Panel): number
  local warning = if chrome.warning(self) then kit.BANNER_HEIGHT + style.SPACE.md else 0
  return self.maxHeight - chrome.height() - headerGap(self) - warning
end

local function drawGrid(self: Panel, actions: cardView.Actions): UiNode
  local isRevealing = noctalia.nowMs() < self.revealUntil
  local room = gridRoom(self)
  local plan = grid.plan(self, room, actions)
  self.isScrolling = plan.height > room

  local revealKey = if isRevealing then self.revealKey else nil
  local nodes = grid.draw(self, plan, actions)
  local pills = if alerts.firing(self) > 0 then alerts.pills(self, grid.width(self)) else nil

  if self.source == "compact" and pills then
    table.insert(nodes, 1, pills)
    pills = nil
  end

  if self.source == "compact" and not self.isScrolling then
    return ui.column({ key = "whole", flexGrow = 1, gap = style.CARD_GAP }, nodes)
  end

  local cards = kit.scroll("grid", grid.width(self), style.CARD_GAP, nodes, revealKey)

  local home = ui.column({ key = "home", flexGrow = 1, gap = 0 }, { cards, grid.drawEnd(self) })

  return if pills
    then ui.column({ key = "alarmed", flexGrow = 1, gap = style.CARD_GAP - tokens.SCROLL_INSET.y }, { pills, home })
    else home
end

local function translated(key: string): () -> string
  return function()
    return noctalia.tr(key)
  end
end

local function formScreens(self: Panel): { [string]: Screen? }
  return {
    options = {
      title = translated("options.title"),
      draw = function()
        return options.draw(self)
      end,
    },
    connections = {
      title = translated("conn.title"),
      draw = function()
        return connections.drawList(self)
      end,
      back = function()
        context.go(self, "options")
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
        return edit.draw(self, {
          delete = function(id)
            deleteCard(self, id)
          end,
          duplicate = function(card)
            context.go(self, "grid")
            duplicate(self, card)
          end,
          sync = function(card)
            syncCard(self, card)
          end,
        })
      end,
      back = function()
        footer.leave(self, edit.isDirty(self), "grid")
      end,
    },
  }
end

local function screens(self: Panel, actions: cardView.Actions): { [string]: Screen? }
  local known = formScreens(self)

  known.grid = {
    draw = function()
      return drawGrid(self, actions)
    end,
  }

  known.alerts = {
    title = translated("alerts.title"),
    draw = function()
      local node, isLong = alerts.page(self, pageRoom(self), actions)
      self.isScrolling = isLong
      return node
    end,
  }

  known.detail = {
    title = function()
      local card = detail.card(self)
      return if card then card.source.dashboardTitle or cardlib.title(card) else ""
    end,
    draw = function()
      return detail.draw(self, actions, {
        open = function(card)
          openLink(self, card)
        end,
        hasValue = function(card)
          return headlineOf(self.states[card.id]) ~= nil
        end,
        copy = function(card)
          copyValue(self, card)
        end,
      })
    end,
  }

  return known
end

local function readShell(self: Panel)
  context.readLook(self)
  motion.readShell(self.animator)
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

-- The height of the content, or nil to follow what it shows.
local function heightOf(self: Panel): number?
  local isScrolling = (self.view == "grid" or self.view == "alerts") and self.isScrolling

  if isScrolling or (self.look.panelHeight == "fixed" and self.view ~= "grid") then
    return self.maxHeight
  end

  return if FREE[self.view] then nil else math.min(FORM_HEIGHT, self.maxHeight)
end

local function screenOf(self: Panel, known: { [string]: Screen? }): Screen
  return assert(known[self.view] or known.grid, "the grid is always there")
end

local function backOf(self: Panel, screen: Screen): () -> ()
  return screen.back or function()
    context.go(self, "grid")
  end
end

local function draw(self: Panel, known: { [string]: Screen? })
  self.isDirty, self.isBehind = false, false
  self.drawnAt = os.clock()
  local content = screenOf(self, known).draw()
  -- A screen whose card is gone sends the panel back to the grid.
  local screen = screenOf(self, known)
  enterScreen(self)

  local title = if screen.title then screen.title() else nil
  local children: { UiNode } = {}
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
  -- The other panels say it in their header.
  local snack = if self.source == "compact" then chrome.snack(self) else nil

  if snack then
    table.insert(children, snack)
  end

  local body = ui.column({ key = "body", flexGrow = 1, gap = style.SPACE.md, align = "stretch" }, children)
  local parts = { body }

  if self.source ~= "compact" then
    table.insert(parts, 1, chrome.header(self, title, backOf(self, screen), not grid.isEmpty(self)))
  end

  panel.render(ui.column({
    width = self.width,
    height = heightOf(self),
    flexGrow = 1,
    gap = headerGap(self),
    align = "stretch",
  }, parts))

  if self.isBehind then
    context.invalidate(self)
  end
end

local function heartbeat(self: Panel)
  local ids: { string } = {}

  for _, card in if self.isOpen and self.config then self.config.cards else {} do
    table.insert(ids, card.id)
  end

  local beat = { id = self.source, open = self.isOpen, cards = ids, t = noctalia.nowMs() }
  noctalia.state.set(keys.HEARTBEAT, beat)
end

local function followCards(self: Panel)
  for _, card in if self.config then self.config.cards else {} do
    cardstates.follow(self.followed, card.id)
  end
end

-- A widget or the launcher asks for a card, maybe a moment before the panel opens.
local function takeFocus(self: Panel, request: any)
  if
    self.source == "compact"
    or type(request) ~= "table"
    or noctalia.nowMs() - (tonumber(request.t) or 0) > FOCUS_MAX_AGE_MS
  then
    return
  end

  if request.alert then
    noctalia.state.set(keys.FOCUS, nil)
    self.alertId = request.alert
    context.go(self, "alerts")
    return
  end

  local card = context.findCard(self, request.id)

  if card == nil then
    return
  end

  noctalia.state.set(keys.FOCUS, nil)

  if request.edit then
    edit.open(self, card)
  elseif request.detail then
    detail.open(self, card)
  else
    context.go(self, "grid")
    context.reveal(self, card.id)
  end
end

local function openCallback(self: Panel, known: { [string]: Screen? }): (any) -> ()
  return function(argument)
    self.isOpen = true
    self.shownView, self.cursor = nil, nil
    self.sizing, self.pointed = nil, nil
    readShell(self)
    motion.forget(self.animator, "")
    lit.clear()

    for _, cardUi in self.cards do
      cardUi.hasEntered, cardUi.hovered, cardUi.leftAt = false, {}, 0
      interaction.leave(cardUi.chart)
    end

    followCards(self)
    local asked = if type(argument) == "string" and argument ~= "" then { id = argument, t = noctalia.nowMs() } else nil
    takeFocus(self, asked or noctalia.state.get(keys.FOCUS))
    panel.setWantsSecondTicks(true)
    heartbeat(self)
    draw(self, known)
    panel.setNeedsFrameTick(true)
  end
end

local function ipcCallback(self: Panel): (string, string) -> ()
  local handlers: { [string]: ((string) -> ())? } = {
    view = function(payload)
      local view: string = string.match(payload, "^%w+") or ""
      local tab: string = string.match(payload, ":(%w+)$") or ""

      if DEPTH[view] and view ~= self.view then
        context.go(self, view)
      end

      if tab ~= "" and view == "add" then
        add.setTab(self, tab)
      elseif tab ~= "" and view == "edit" then
        edit.setTab(self, tab)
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
    local isNewService = self.config == nil or self.config.startedAt ~= config.startedAt
    self.config = config

    if self.isOpen and isNewService then
      heartbeat(self)
    end

    context.mark(self)
    followCards(self)
    context.invalidate(self)
  end)

  noctalia.state.watch(keys.STATUS, function(status)
    self.status = status
    context.invalidate(self)
  end)

  noctalia.state.watch(keys.ALERTS, function(value)
    self.alerts = value
    context.mark(self)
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

local function isMoving(self: Panel): boolean
  local isLive = self.view == "grid" and grid.isLive(self)
  local isSkeleton = self.preview ~= nil and self.preview.isLoading

  return motion.isActive(self.animator) or isLive or isSkeleton or context.isLingering(self)
end

-- One frame: move the springs, draw if something changed, and stop asking for frames once still.
local function frame(self: Panel, known: { [string]: Screen? }, deltaMs: number)
  if not self.isOpen then
    return
  end

  local wasMoving = motion.tick(self.animator, deltaMs)
  local isResting = resize.isResting(self)
  local isWaiting = context.tickPreview(self) or isResting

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

  self.queue.expire(noctalia.nowMs())
  -- The settings can change while the panel is open.
  context.readLook(self)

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

function M.new(source: context.Source, isExpanded: boolean, width: number): App
  local self = context.new(source, isExpanded, width)
  local actions = cardActions(self)
  local known = screens(self, actions)
  local seconds, theme = 0, palette.stamp()
  context.mark(self)
  followCards(self) -- here and not on opening: reading many models takes longer than that may
  watchService(self)
  lit.start(function()
    context.invalidate(self)
  end)

  return {
    open = openCallback(self, known),
    close = function()
      close(self)
    end,
    frame = function(deltaMs)
      frame(self, known, deltaMs)
    end,
    configure = function()
      self.look = looks.read() -- a new one, so that what was drawn with the old sizes is drawn again
      readShell(self)
      context.invalidate(self)
    end,
    second = function()
      seconds += 1
      second(self, seconds)

      -- Nothing tells of a new theme, and the colors of the series are worked out from it.
      if palette.stamp() ~= theme then
        theme = palette.stamp()
        context.invalidate(self)
      end
    end,
    ipc = ipcCallback(self),
    key = function(chord)
      keyboard.press(self, chord, actions, function()
        backOf(self, screenOf(self, known))()
      end)
    end,
  }
end

return table.freeze(M)
