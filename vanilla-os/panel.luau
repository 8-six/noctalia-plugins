--!strict
-- [[panel]] The state of the system, its two versions, the apps with an update and how often it updates by itself.

local actions = require("./lib/actions.luau")
local appsCard = require("./panel/apps.luau")
local client = require("./lib/client.luau")
local hero = require("./panel/hero.luau")
local keys = require("./lib/keys.luau")
local motion = require("./panel/motion.luau")
local schedule = require("./panel/schedule.luau")
local snapshot = require("./lib/snapshot.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tokens = require("./lib/tokens.luau")
local versions = require("./panel/versions.luau")

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local FRESH_REQUEST_MS = 3000

local isOpen = false
local confirmation: actions.Confirmation? = nil
local state = motion.new()
local lastCheck = ""

local draw: () -> ()

local function ask(view: actions.Confirmation?)
  confirmation = view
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

local handlers: hero.Handlers = {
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

local function header(): UiNode
  return ui.column({ key = "header", align = "start" }, {
    ui.label({ text = noctalia.tr("title"), fontSize = style.TYPE.header, fontWeight = "bold", maxLines = 1 }),
    ui.label({
      key = "check",
      text = lastCheck,
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
      maxLines = 1,
      visible = lastCheck ~= "",
    }),
  })
end

local function cards(current: snapshot.Snapshot): { UiNode }
  local children = { hero.draw(current, confirmation, state, WIDTH, handlers) }
  local both = versions.draw(current, WIDTH, confirmation == nil and not current.isRestarting, function()
    run("back")
  end)
  local updates = if current.phase == "unsupported"
    then nil
    else schedule.draw(current, WIDTH, function(picked)
      client.send("schedule", picked)
    end)

  local programs = appsCard.draw(client.apps(), state, WIDTH, function(target)
    client.send("update_app", target)
  end)

  if both then
    table.insert(children, both)
  end

  if updates then
    table.insert(children, updates)
  end

  if programs then
    table.insert(children, programs)
  end

  return children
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

  lastCheck = if current then text.lastCheck(current) else noctalia.tr("starting")
  local children = { header() }

  if current then
    table.move(cards(current), 1, 4, 2, children)
  end

  panel.render(ui.column({ gap = style.SPACE.md, align = "stretch" }, children))
  local apps = client.apps()
  local isRunning = hero.isRunning(current) or (apps ~= nil and apps.updating ~= nil)
  panel.setNeedsFrameTick(style.motionSpeed() > 0 and (isRunning or motion.isSliding(state)))
end

local function takeRequest(request: client.View?)
  -- The VM outlives the panel, and onOpen takes the request of a closed one.
  if isOpen and request and noctalia.nowMs() - request.t < FRESH_REQUEST_MS then
    noctalia.state.set(keys.PANEL_VIEW, nil)
    ask(request.view)
  end
end

function onOpen()
  isOpen, confirmation, state = true, nil, motion.new()
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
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

function onFrameTick(deltaMs: string)
  motion.tick(state, tonumber(deltaMs) or 0)
  draw()
end

-- Only the age of the last check changes with time.
function update()
  local current = client.snapshot()

  if isOpen and current and text.lastCheck(current) ~= lastCheck then
    draw()
  end
end

noctalia.state.watch(keys.SNAPSHOT, draw)
noctalia.state.watch(keys.APPS, draw)
noctalia.state.watch(keys.PANEL_VIEW, takeRequest)
