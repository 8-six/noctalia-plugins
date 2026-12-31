--!strict
-- [[panel]] What needs the user or is under way, the updates to choose from, the version in use, and a page with
-- the rest.

local actions = require("./lib/actions.luau")
local areas = require("./panel/areas.luau")
local band = require("./panel/band.luau")
local checklist = require("./panel/checklist.luau")
local client = require("./lib/client.luau")
local container = require("./lib/container.luau")
local details = require("./panel/details.luau")
local header = require("./panel/header.luau")
local keys = require("./lib/keys.luau")
local layers = require("./panel/layers.luau")
local lit = require("./shared/lit.luau")
local mirror = require("./shared/mirror.luau")
local mosaic = require("./panel/mosaic.luau")
local motion = require("./panel/motion.luau")
local rooms = require("./panel/room.luau")
local schedule = require("./panel/schedule.luau")
local selection = require("./lib/selection.luau")
local slots = require("./panel/slots.luau")
local snapshot = require("./lib/snapshot.luau")
local steps = require("./panel/steps.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local updates = require("./panel/updates.luau")
local versions = require("./panel/versions.luau")

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local FRESH_REQUEST_MS = 3000

local DESIGNS: { [style.Layout]: ((areas.View) -> UiNode)? } = {
  layers = layers.draw,
  slots = slots.draw,
  mosaic = mosaic.draw,
}

local isOpen = false
local opened: areas.Id? = nil
local isInDetails = false
local choices: selection.Choices = {}
local confirmation: actions.Confirmation? = nil
local state = motion.new()
local lastCheck = ""
local lastTime: string? = nil

local draw: () -> ()

local function ask(view: actions.Confirmation?)
  confirmation, isInDetails = view, false
  draw()
end

local function showDetails(isShown: boolean)
  isInDetails = isShown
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

local updateHandlers: updates.Handlers = {
  check = function()
    run("check")
  end,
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
}

local areaHandlers: areas.Handlers = {
  run = run,
  choose = updateHandlers.choose,
  update = updateHandlers.update,
  open = function(id)
    opened = if opened == id then nil else id
    draw()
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
        showDetails(true)
      end, canOpen)
    )
  end

  return header.home(noctalia.tr("title"), lastCheck, width, buttons)
end

local function cards(current: snapshot.Snapshot, width: number, rows: number): { UiNode }
  if isInDetails and details.has(current) then
    local automatic = schedule.draw(current, width, function(picked)
      client.send("schedule", picked)
    end)

    return details.page(current, automatic, width, function()
      showDetails(false)
    end)
  end

  local children = { top(current, width) }
  local canAct = confirmation == nil and not current.isRestarting

  local function add(card: UiNode?)
    if card then
      table.insert(children, card)
    end
  end

  local data: checklist.Data = { current = current, apps = client.apps(), containers = client.containers() }
  local design = DESIGNS[style.layout()]

  if design then
    add(band.draw(current, confirmation, state, width, handlers))
    add(design({
      data = data,
      choices = choices,
      opened = opened,
      canAct = canAct,
      state = state,
      width = width,
      handlers = areaHandlers,
    }))

    -- The partitions say it themselves.
    if style.layout() ~= "slots" then
      add(versions.draw(current, width, canAct, function()
        run("back")
      end))
    end

    return children
  end

  local hasSteps = steps.has(current) and confirmation == nil

  if hasSteps then
    add(steps.draw(current, state, width, run))
  else
    add(band.draw(current, confirmation, state, width, handlers))
  end

  -- In the previous version, the band has the button that matters.
  local isFirst = not hasSteps and current.phase ~= "previous"
  add(updates.draw(data, choices, isFirst, confirmation ~= nil, rows, state, width, updateHandlers))
  add(versions.draw(current, width, canAct, function()
    run("back")
  end))

  return children
end

local function roomFor(current: snapshot.Snapshot, isPage: boolean): rooms.Room
  local data: checklist.Data = { current = current, apps = client.apps(), containers = client.containers() }

  if isPage then
    return rooms.ofPage(current.system)
  elseif DESIGNS[style.layout()] == nil then
    return rooms.of(data, steps.has(current), confirmation ~= nil)
  end

  local openRows = 0

  if opened == "containers" then
    openRows = #data.containers
  elseif opened == "apps" and data.apps then
    openRows = #data.apps.list
  end

  return rooms.ofDesign(data, openRows, confirmation ~= nil)
end

-- As tall as what it shows or, on a screen too short for that, a page that scrolls.
local function content(current: snapshot.Snapshot): UiNode
  local isPage = isInDetails and details.has(current)
  local room = roomFor(current, isPage)
  local height = room.scrollHeight
  local page = if isPage then "details" else "cards"
  local opacity = 1

  -- The band does its own when the cards are back.
  if isPage then
    motion.show(state, page)
    opacity = motion.opacity(motion.entrance(state))
  end

  if height == nil then
    return ui.column(
      { key = page, gap = style.GAP.block, align = "stretch", opacity = opacity },
      cards(current, WIDTH, room.rows)
    )
  end

  local inset = tokens.SCROLL_INSET.x

  return ui.column({
    key = `{page}:scrolling`,
    opacity = opacity,
    width = WIDTH + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.scroll(
      { key = "page", flexGrow = 1, gap = style.GAP.block, align = "stretch" },
      cards(current, WIDTH - tokens.SCROLL_GUTTER, room.rows)
    ),
  })
end

-- Whether something in the panel moves by itself.
local function isMoving(current: snapshot.Snapshot?): boolean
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
  isOpen, isInDetails, choices, confirmation, state = true, false, {}, nil, motion.new()
  opened = nil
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

-- What the arrow of the details does, or the "no" of a question.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and (confirmation or isInDetails) then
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
noctalia.state.watch(keys.PANEL_VIEW, takeRequest)
