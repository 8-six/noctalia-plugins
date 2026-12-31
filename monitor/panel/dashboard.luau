--!strict
-- A panel whose cards can be arranged: its header, the cards on the shared board, and the screens to set one up.

local apps = require("./app.luau")
local arrangements = require("../lib/arrangement.luau")
local bento = require("../shared/bento.luau")
local board = require("../shared/board.luau")
local cards = require("./cards.luau")
local clicks = require("../shared/clicks.luau")
local client = require("../lib/client.luau")
local cursors = require("../shared/cursor.luau")
local format = require("../lib/format.luau")
local headings = require("./heading.luau")
local keyboard = require("./keyboard.luau")
local keys = require("../lib/keys.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local lit = require("../shared/lit.luau")
local maindisk = require("../lib/maindisk.luau")
local menu = require("./menu.luau")
local motion = require("../shared/motion.luau")
local resource = require("./resource.luau")
local sample = require("../lib/sample.luau")
local screen = require("../shared/screen.luau")
local selections = require("./selection.luau")
local setup = require("./setup.luau")
local style = require("../ui/style.luau")
local tile = require("./tile.luau")
local tokens = require("../shared/tokens.luau")
local toolbar = require("../shared/toolbar.luau")
local views = require("./view.luau")

type Arrangement = arrangements.Arrangement
type Memo = { signature: string, node: UiNode }
type Notice = { message: string, isError: boolean, untilMs: number, undo: (() -> ())? }

export type Dashboard = {
  app: apps.App,
  design: cards.Design,
  selection: selections.Selection,
  board: board.Board,
  animator: motion.Animator,
  arrangement: Arrangement,
  screen: "home" | "card" | "add" | "details",
  editing: string, -- id of the card on the screens `card` and `details`
  cursor: string?, -- id of the card that the arrows chose
  clicks: clicks.Clicks,
  revision: number, -- changes with whatever a card draws
  drawn: views.View?, -- the one of `revision`
  memos: { [string]: Memo? },
  notice: Notice?,
  focusedAt: number, -- moment of the last focus it took
}

local NOTICE_MS = 10000
local FOCUS_MS = 5000 -- an older one was for a panel that did not open
local DEFAULT_GESTURE = "single"
local LIST = "processes" -- the card that `selection` belongs to
local BACK: { [string]: boolean? } = { ["alt+Left"] = true, ["ctrl+i"] = true, ["ctrl+k"] = true }
local PADDING = 2 * tokens.PANEL_PADDING -- the host's own, above and below

local M = {}

local function invalidate(self: Dashboard)
  self.revision += 1
  apps.invalidate(self.app)
end

local function say(self: Dashboard, key: string, isError: boolean, undo: (() -> ())?)
  self.notice = {
    message = noctalia.tr(key),
    isError = isError,
    untilMs = noctalia.nowMs() + NOTICE_MS,
    undo = undo,
  }
end

local function save(self: Dashboard, arrangement: Arrangement)
  self.arrangement = arrangement
  self.selection.columns = arrangement.columns

  if not arrangements.save(self.app.id, arrangement) then
    say(self, "arrange.failed", true)
  end

  invalidate(self)
end

-- Saves a change that a click can take back.
local function change(self: Dashboard, key: string, arrangement: Arrangement)
  local before = self.arrangement

  say(self, key, false, function()
    self.notice = nil
    save(self, before)
  end)
  save(self, arrangement)
end

local function shownIds(self: Dashboard, view: views.View): ({ string }, { string })
  local shown: { string }, hidden: { string } = {}, {}

  for _, id in cards.present(view, self.design.ids) do
    table.insert(if self.arrangement.hidden[id] then hidden else shown, id)
  end

  return shown, hidden
end

local function hide(self: Dashboard, view: views.View, id: string)
  local changed = table.clone(self.arrangement)
  changed.hidden = table.clone(changed.hidden)
  changed.hidden[id] = true
  changed.places = bento.copy(changed.places or self.design.start(view))
  local places = changed.places

  if places then
    places[id] = nil
  end

  change(self, "arrange.removed", changed)
end

local function show(self: Dashboard, id: string)
  local changed = table.clone(self.arrangement)
  changed.hidden = table.clone(changed.hidden)
  changed.hidden[id] = nil
  self.screen = "home"
  save(self, changed)
end

local function reset(self: Dashboard)
  change(
    self,
    "arrange.reset_done",
    { hidden = {}, looks = self.arrangement.looks, columns = self.arrangement.columns }
  )
end

local function choose(self: Dashboard, id: string, name: string, value: string?)
  local changed = table.clone(self.arrangement)
  local look: { [string]: string? } = table.clone(changed.looks[id] or {}) :: any
  look[name] = value
  changed.looks = table.clone(changed.looks)
  changed.looks[id] = look :: any
  save(self, changed)
end

local function go(self: Dashboard, to: "home" | "card" | "details", id: string?)
  self.screen, self.editing = to, id or self.editing
  invalidate(self)
end

local function gesture(): string
  return tostring(noctalia.getConfig("card_open") or DEFAULT_GESTURE)
end

local function click(self: Dashboard, id: string)
  local isDouble = clicks.isDouble(self.clicks, id, noctalia.nowMs())

  if isDouble or gesture() == "single" then
    go(self, "details", id)
  end
end

local function paint(self: Dashboard, id: string, draw: () -> UiNode): UiNode
  local node = style.using(self.arrangement.looks[id] or {}, draw)

  if self.screen ~= "home" then
    return node
  end

  if id ~= LIST and not self.board.isArranging and gesture() ~= "none" then
    node.props.onClick = function()
      click(self, id)
    end
    lit.on(id, node, style.cardLit())
  end

  if self.cursor == id then
    node.props.border = "primary"
  end

  return node
end

-- It keeps the node of a card until something in it changes, so that a drag stays cheap.
local function drawCard(self: Dashboard, view: views.View, id: string, size: cards.Size): UiNode
  local isLit, isArranging = lit.isOn(id), self.board.isArranging
  local signature = `{self.revision}:{size.width}:{size.height}:{isLit}:{isArranging}`
  local memo = self.memos[id]

  if memo and memo.signature == signature then
    return memo.node
  end

  local node = paint(self, id, function()
    return self.design.draw(id, view, size)
  end)
  self.memos[id] = { signature = signature, node = node }

  return node
end

local function itemOf(self: Dashboard, view: views.View, id: string): board.Item
  local kind = cards.kind(id)

  return {
    id = id,
    least = kind.least,
    size = kind.size,
    tools = {
      {
        key = "edit",
        glyph = "settings",
        tooltip = noctalia.tr("setup.title"),
        run = function()
          go(self, "card", id)
        end,
      },
      {
        key = "delete",
        glyph = "trash",
        tooltip = noctalia.tr("arrange.remove"),
        run = function()
          hide(self, view, id)
        end,
      },
    },
    draw = function(width, height, rows)
      return drawCard(self, view, id, { width = width, height = height, rows = rows })
    end,
  }
end

local function lookOf(): board.Look
  return {
    gap = layout.GAP,
    row = (tile.height() + layout.GAP) / cards.TILE_ROWS,
    corner = style.radius(tokens.RADIUS.xl),
  }
end

-- What the header leaves for the cards.
local function roomOf(): number
  return screen.room(style.uiScale()).height - PADDING - layout.HEADER - layout.GAP
end

local function drawBoard(self: Dashboard, view: views.View, shown: { string }): UiNode
  local items: { board.Item } = {}

  for i, id in shown do
    items[i] = itemOf(self, view, id)
  end

  local look = lookOf()
  local start = self.arrangement.places or self.design.start(view)
  local room = roomOf()
  local plan = board.plan(self.board, items, start, look, self.design.width)
  local isScrolling = plan.height > room

  if isScrolling then
    plan = board.plan(self.board, items, start, look, self.design.width - tokens.SCROLL_GUTTER)
  end

  local node = board.draw(self.board, plan)

  return if isScrolling then ui.scroll({ key = "cards", height = room }, { node }) else node
end

local function noticeOf(self: Dashboard): toolbar.Notice?
  local notice = self.notice

  if notice == nil or noctalia.nowMs() > notice.untilMs then
    return nil
  end

  return {
    message = notice.message,
    isError = notice.isError,
    opacity = 1,
    action = if notice.undo then { label = noctalia.tr("arrange.undo"), run = notice.undo } else nil,
  }
end

local function brand(view: views.View): UiNode
  local uptime = format.duration(view.current.uptimeSeconds)

  return ui.row({ key = "brand", gap = style.SPACE.sm, align = "center", paddingH = style.SPACE.xs }, {
    label.value(noctalia.tr("title"), { fontWeight = "semibold" }),
    label.quiet(noctalia.tr("uptime", { time = uptime })),
  })
end

local function heading(self: Dashboard, words: string): UiNode
  return ui.row({ key = "heading", gap = style.SPACE.sm, align = "center" }, {
    toolbar.button("back", "arrow-left", noctalia.tr("setup.back"), function()
      go(self, "home")
    end),
    label.value(words, { fontSize = style.TYPE.title, fontWeight = "bold" }),
  })
end

local function header(self: Dashboard, left: UiNode, canAdd: boolean): UiNode
  local isHome = self.screen == "home"

  return ui.row({ key = "header", height = layout.HEADER, align = "center" }, {
    left,
    ui.spacer({ key = "gap", flexGrow = 1 }),
    toolbar.draw({
      board = self.board,
      notice = noticeOf(self),
      width = self.design.width,
      fontSize = style.TYPE.dense,
      gap = style.SPACE.sm,
      buttons = if isHome then { toolbar.arrangeButton(self.board) } else {},
      arrange = if isHome
        then {
          onAdd = if canAdd
            then function()
              self.screen = "add"
              invalidate(self)
            end
            else nil,
          onReset = function()
            reset(self)
          end,
        }
        else nil,
    }),
  })
end

-- The same disk in every panel, since the service measures only one.
local function diskChoice(mounts: { sample.Mount }): UiNode
  local paths: { string } = {}

  for i, mount in mounts do
    paths[i] = mount.path
  end

  table.sort(paths)

  return setup.disk(paths, maindisk.chosen(), maindisk.choose)
end

local function setupCard(self: Dashboard, view: views.View): UiNode
  local id = self.editing
  local places = self.arrangement.places or self.design.start(view)
  local place = places[id] or { x = 0, y = 0, w = cards.kind(id).size.w, h = cards.kind(id).size.h }
  local look, unit = lookOf(), (self.design.width + layout.GAP) / bento.COLUMNS

  local preview = drawCard(self, view, id, {
    width = place.w * unit - layout.GAP,
    height = place.h * look.row - layout.GAP,
    rows = place.h,
  })

  local more: { UiNode } = {}

  if id == LIST then
    local selection = self.selection
    more[1] = setup.columns(selections.columnsOf(selection), selection.columns == nil, function(choice)
      selections.saveColumns(selection, choice)
    end)
  elseif id == "disks" then
    more[1] = diskChoice(view.current.disks.mounts)
  end

  return setup.card(
    cards.choices(id),
    self.arrangement.looks[id] or {},
    preview,
    more,
    self.design.width,
    function(name, value)
      choose(self, id, name, value)
    end
  )
end

local function content(self: Dashboard, view: views.View): (UiNode, UiNode, boolean)
  local shown, hidden = shownIds(self, view)

  if self.screen == "card" and table.find(shown, self.editing) then
    return heading(self, noctalia.tr("setup.of", { card = noctalia.tr(self.editing) })), setupCard(self, view), false
  elseif self.screen == "details" and table.find(shown, self.editing) then
    local id = self.editing
    local page = paint(self, id, function()
      return resource.draw(id, view, self.design.width)
    end)

    return heading(self, noctalia.tr(if id == "cores" then "processor" else id)), page, false
  elseif self.screen == "add" and #hidden > 0 then
    local list = setup.add(hidden, self.design.width, function(id)
      show(self, id)
    end)

    return heading(self, noctalia.tr("arrange.add")), list, false
  end

  self.screen = "home"

  -- Only the board scrolls.
  if self.board.isArranging or self.arrangement.places or self.design.height(view) > roomOf() then
    return brand(view), drawBoard(self, view, shown), #hidden > 0
  end

  local usual = self.design.usual(view, function(id, draw)
    return paint(self, id, draw)
  end)

  return brand(view), usual, #hidden > 0
end

local function draw(self: Dashboard, view: views.View): UiNode
  if self.drawn ~= view then
    self.drawn = view
    self.revision += 1
  end

  local left, body, canAdd = content(self, view)

  return ui.column({ key = "dashboard", width = self.design.width, gap = layout.GAP }, {
    header(self, left, canAdd),
    body,
  })
end

-- Whether the arrows chose a card that has details.
local function openCursor(self: Dashboard): boolean
  local id = self.cursor

  if id == nil or id == LIST then
    return false
  end

  go(self, "details", id)

  return true
end

-- Goes where the launcher or a notification asked.
local function focus(self: Dashboard)
  local wanted = client.focus()
  local at = if wanted then wanted.t or 0 else 0

  if wanted == nil or at <= self.focusedAt or noctalia.nowMs() - at > FOCUS_MS then
    return
  end

  self.focusedAt = at

  if wanted.app then
    go(self, "home")
    selections.showApp(self.selection, wanted.app)
  elseif wanted.card then
    go(self, "details", wanted.card)
  end
end

function M.new(id: string, designOf: (selection: selections.Selection) -> cards.Design): Dashboard
  local self: Dashboard

  local function onChange()
    invalidate(self)
  end

  local animator = motion.new()
  local arrangement = arrangements.load(id)
  local selection = selections.new({
    animator = animator,
    onChange = onChange,
    onColumns = function(choice)
      local changed = table.clone(self.arrangement)
      changed.columns = choice
      save(self, changed)
    end,
    onEnter = function()
      return openCursor(self)
    end,
  })
  selection.columns = arrangement.columns

  local created: Dashboard = {
    app = apps.new(id, function(view)
      return draw(self, view)
    end),
    design = designOf(selection),
    selection = selection,
    board = board.new(animator, function()
      apps.invalidate(self.app)
    end, function(places, onSaved)
      local changed = table.clone(self.arrangement)
      changed.places = places
      save(self, changed)
      onSaved()
    end),
    animator = animator,
    arrangement = arrangement,
    screen = "home",
    editing = "",
    clicks = clicks.new(),
    revision = 0,
    memos = {},
    focusedAt = 0,
  }
  self = created
  noctalia.state.watch(keys.FOCUS, function()
    if self.app.isOpen then
      focus(self)
    end
  end)
  lit.start(function()
    apps.invalidate(self.app)
  end)

  return created
end

function M.open(self: Dashboard)
  self.screen, self.notice, self.cursor = "home", nil, nil
  self.board.isArranging, self.board.holding = false, nil
  motion.readShell(self.animator)
  motion.forget(self.animator, "")
  lit.clear()
  selections.reset(self.selection)
  focus(self)
  apps.open(self.app)
end

function M.close(self: Dashboard)
  apps.close(self.app)
end

function M.follow(self: Dashboard)
  motion.readShell(self.animator)
  apps.follow(self.app)
end

-- Moves the springs, draws if something changed, and stops asking for frames once all is still.
function M.frame(self: Dashboard, deltaMs: number)
  local hasMoved = motion.tick(self.animator, deltaMs)

  if motion.isActiveFor(self.animator, headings.SPRING) then
    self.revision += 1
  end

  if self.app.isDirty or hasMoved then
    apps.draw(self.app)
  end

  if not self.app.isDirty and not motion.isActive(self.animator) then
    panel.setNeedsFrameTick(false)
  end
end

local function moveCursor(self: Dashboard, view: views.View, direction: cursors.Direction)
  local shown = shownIds(self, view)
  local places: bento.Places = {}

  for id, place in self.arrangement.places or self.design.start(view) do
    places[id] = if table.find(shown, id) then place else nil
  end

  self.cursor = cursors.next(places, self.cursor, direction)
  invalidate(self)
end

-- On the grid, the keys act on the card that the arrows chose.
local function arrange(self: Dashboard, view: views.View, chord: string)
  local id = self.cursor

  if id == nil then
    return
  elseif chord == "ctrl+k" then
    go(self, "card", id)
  elseif chord == "Delete" then
    self.cursor = nil
    hide(self, view, id)
  end
end

local function pressHome(self: Dashboard, view: views.View, chord: string)
  local direction = cursors.direction(chord)

  if direction then
    moveCursor(self, view, direction)
  elseif chord == "ctrl+e" then
    board.toggle(self.board)
  elseif self.board.isArranging then
    arrange(self, view, chord)
  elseif self.arrangement.hidden[LIST] or not table.find(self.design.ids, LIST) then
    if chord == "ctrl+i" then
      openCursor(self)
    end
  elseif chord ~= "ctrl+i" or not openCursor(self) then
    self.cursor = nil
    keyboard.press(self.selection, chord)
  end
end

function M.onKey(self: Dashboard, chord: string)
  local view = self.app.view

  if view == nil or noctalia.getConfig("shortcuts") == false then
    return
  elseif self.screen == "home" then
    pressHome(self, view, chord)
  elseif BACK[chord] then
    go(self, "home")
  end
end

-- What was chosen in a menu of the list.
function M.onMenu(self: Dashboard, action: string, context: string)
  menu.choose(self.selection, action, context)
end

return table.freeze(M)
