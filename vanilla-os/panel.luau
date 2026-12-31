--!strict
-- [[panel]] What needs the user or is under way, the updates to choose from, the version in use, and a page with
-- the rest.

local actions = require("./lib/actions.luau")
local areas = require("./panel/areas.luau")
local band = require("./panel/band.luau")
local client = require("./lib/client.luau")
local container = require("./lib/container.luau")
local details = require("./panel/details.luau")
local header = require("./panel/header.luau")
local keys = require("./lib/keys.luau")
local lit = require("./shared/lit.luau")
local log = require("./panel/log.luau")
local mirror = require("./shared/mirror.luau")
local motion = require("./panel/motion.luau")
local others = require("./panel/others.luau")
local rooms = require("./panel/room.luau")
local schedule = require("./panel/schedule.luau")
local selection = require("./lib/selection.luau")
local snapshot = require("./lib/snapshot.luau")
local style = require("./ui/style.luau")
local system = require("./panel/system.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local versions = require("./panel/versions.luau")

type Page = "details" | "log"

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local FRESH_REQUEST_MS = 3000

local isOpen = false
local opened: areas.Id? = nil
local page: Page? = nil
local shownLog = log.SYSTEM
local isLogOpen = false -- in the card of the system
local choices: selection.Choices = {}
local confirmation: actions.Confirmation? = nil
local state = motion.new()
local lastCheck = ""
local lastTime: string? = nil

local draw: () -> ()

local function ask(view: actions.Confirmation?)
  confirmation, page = view, nil
  draw()
end

local function show(shown: Page?)
  page = shown
  draw()
end

local function run(action: actions.Action)
  local needed = actions.confirmation(action)

  if needed then
    ask(needed)
  else
    client.send(action)
  end
end

local handlers: band.Handlers = {
  run = run,
  confirm = function()
    if confirmation then
      client.send(confirmation)
    end

    ask(nil)
  end,
  dismiss = function()
    ask(nil)
  end,
}

local areaHandlers: areas.Handlers = {
  run = run,
  choose = function(ids, isChecked)
    choices = selection.with(choices, ids, isChecked)
    draw()
  end,
  update = function(ids)
    client.update(ids)

    -- An app leaves the list once it is updated. A container stays, and would be updated again with the next app.
    for _, id in ids do
      if container.isContainer(id) then
        choices = selection.with(choices, { id }, false)
      end
    end
  end,
  open = function(id)
    opened = if opened == id then nil else id
    draw()
  end,
  log = function(id)
    if id == log.SYSTEM and style.progress() == "steps" then
      isLogOpen = not isLogOpen
      draw()
    else
      shownLog = id
      show("log")
    end
  end,
}

local function top(current: snapshot.Snapshot, width: number): UiNode
  local buttons: { UiNode } = {}

  if current.phase ~= "unsupported" then
    local canCheck = actions.has(current.phase, "check") and not current.isChecking
    table.insert(
      buttons,
      header.button("check", "refresh", noctalia.tr("action.check"), function()
        run("check")
      end, canCheck)
    )
  end

  if details.has(current) then
    local canOpen = confirmation == nil and not current.isRestarting
    table.insert(
      buttons,
      header.button("details", "settings", noctalia.tr("details.title"), function()
        show("details")
      end, canOpen)
    )
  end

  return header.home(noctalia.tr("title"), lastCheck, width, buttons)
end

local function detailsPage(current: snapshot.Snapshot, width: number): { UiNode }
  local automatic = schedule.draw(current, width, function(picked)
    client.send("schedule", picked)
  end)

  return details.page(current, automatic, width, function()
    show(nil)
  end)
end

local function logPage(width: number): { UiNode }
  local sources = log.sources(client.progress(), client.containers())

  return log.page(sources, shownLog, width, rooms.height(), function(id)
    shownLog = id
    draw()
  end, function()
    show(nil)
  end)
end

local function cards(view: areas.View): { UiNode }
  local current, width = view.data.current, view.width
  local children = { top(current, width) }
  table.insert(children, band.draw(current, confirmation, state, width, handlers) :: any)
  table.insert(children, system.draw(view) :: any)
  table.insert(children, others.draw(view) :: any)
  table.insert(
    children,
    versions.draw(current, width, view.canAct, function()
      run("back")
    end) :: any
  )

  return children
end

local function viewOf(current: snapshot.Snapshot, width: number): areas.View
  return {
    data = { current = current, apps = client.apps(), containers = client.containers() },
    choices = choices,
    opened = opened,
    told = client.progress(),
    isLogOpen = isLogOpen,
    canAct = confirmation == nil and not current.isRestarting,
    state = state,
    width = width,
    handlers = areaHandlers,
  }
end

-- As tall as what it shows or, on a screen too short for that, a page that scrolls.
local function content(current: snapshot.Snapshot): UiNode
  local shown: Page? = if page == "details" and not details.has(current) then nil else page
  local view = viewOf(current, WIDTH)
  local height: number? = nil
  local opacity = 1

  -- The band does its own when the cards are back.
  if shown then
    motion.show(state, shown)
    opacity = motion.opacity(motion.entrance(state))
  end

  if shown == "log" then
    return ui.column({ key = "log", gap = style.GAP.block, align = "stretch", opacity = opacity }, logPage(WIDTH))
  elseif shown == "details" then
    height = rooms.ofPage(current.system)
  else
    height = rooms.ofCards(view, confirmation ~= nil)
  end

  local function children(width: number): { UiNode }
    return if shown then detailsPage(current, width) else cards(viewOf(current, width))
  end

  if height == nil then
    return ui.column(
      { key = shown or "cards", gap = style.GAP.block, align = "stretch", opacity = opacity },
      children(WIDTH)
    )
  end

  local inset = tokens.SCROLL_INSET.x

  return ui.column({
    key = `{shown or "cards"}:scrolling`,
    opacity = opacity,
    width = WIDTH + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.scroll(
      { key = "page", flexGrow = 1, gap = style.GAP.block, align = "stretch" },
      children(WIDTH - tokens.SCROLL_GUTTER)
    ),
  })
end

-- Whether something in the panel moves by itself.
local function isMoving(current: snapshot.Snapshot?): boolean
  -- The page of a log only changes with the log.
  if page == "log" then
    return motion.isSliding(state)
  end

  local apps = client.apps()
  local isUpdating = apps ~= nil and apps.updating ~= nil

  for _, box in client.containers() do
    isUpdating = isUpdating or box.isUpdating
  end

  return isUpdating or band.isRunning(current) or motion.isSliding(state)
end

function draw()
  if not isOpen then
    return
  end

  local current = client.snapshot()

  -- A question can lose its point while it waits for an answer.
  if confirmation and (current == nil or not actions.has(current.phase, confirmation)) then
    confirmation = nil
  end

  lastTime = if current then text.time(current) else nil
  lastCheck = if current then text.lastCheck(current) else noctalia.tr("starting")
  panel.render(if current then content(current) else header.home(noctalia.tr("title"), lastCheck, WIDTH, {}))
  panel.setNeedsFrameTick(style.motionSpeed() > 0 and isMoving(current))
end

local function takeRequest(request: client.View?)
  -- The VM outlives the panel, and onOpen takes the request of a closed one.
  if isOpen and request and noctalia.nowMs() - request.t < FRESH_REQUEST_MS then
    noctalia.state.set(keys.PANEL_VIEW, nil)
    ask(request.view)
  end
end

function onOpen()
  isOpen, page, choices, confirmation, state = true, nil, {}, nil, motion.new()
  opened, isLogOpen = nil, false
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  draw()
  takeRequest(noctalia.state.get(keys.PANEL_VIEW))
end

function onClose()
  isOpen = false
  noctalia.state.set(keys.PANEL_OPEN, false)
  panel.setNeedsFrameTick(false)
end

function onExit()
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onConfigChanged()
  style.follow()
  draw()
end

-- What the arrow of a page does, or the "no" of a question.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and (confirmation or page) then
    ask(nil)
  end
end

function onFrameTick(deltaMs: string)
  motion.tick(state, tonumber(deltaMs) or 0)
  draw()
end

-- Only the age of the last check and the time of an update change by themselves.
function update()
  local current = if isOpen then client.snapshot() else nil

  if current and (text.lastCheck(current) ~= lastCheck or text.time(current) ~= lastTime) then
    draw()
  end
end

lit.start(draw)
mirror.watch(keys.SNAPSHOT, draw)
mirror.watch(keys.APPS, draw)
mirror.watch(keys.CONTAINERS, draw)
mirror.watch(keys.PROGRESS, draw)
noctalia.state.watch(keys.PANEL_VIEW, takeRequest)
