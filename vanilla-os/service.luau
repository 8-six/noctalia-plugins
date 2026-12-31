--!strict
-- [[service]] The only entry that talks to ABRoot, Flatpak, VSO and apx. It watches ABRoot's files, runs
-- the commands and publishes what the other entries show.

local apps = require("./service/app.luau")
local client = require("./lib/client.luau")
local container = require("./lib/container.luau")
local containers = require("./service/containers.luau")
local flatpak = require("./lib/flatpak.luau")
local flatpaks = require("./service/flatpaks.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local progress = require("./service/progress.luau")
local selection = require("./lib/selection.luau")

local TICK_MS = 1000
local FIRST_CHECK_MS = 30000 -- leaves the login and the network alone
local CHECK_SCAN_MS = 60000

local app = apps.new()
local flatpakState = flatpaks.new()
local containerState = containers.new()
local progressState = progress.new()
local nextScan = noctalia.nowMs() + FIRST_CHECK_MS

-- Also `noctalia msg plugin 8-six/vanilla-os:service all <command>`.
local COMMANDS: { [string]: (() -> ())? } = {
  check = function()
    apps.check(app)
    flatpaks.check(flatpakState)
    containers.find(containerState)
  end,
  update = function()
    apps.update(app)
  end,
  update_all = function()
    apps.update(app)
    flatpaks.update(flatpakState, { flatpak.ALL })
  end,
  cancel = function()
    apps.cancel(app)
  end,
  update_apps = function()
    flatpaks.update(flatpakState, { flatpak.ALL })
  end,
  update_packages = function()
    containers.update(containerState, { container.VSO })
  end,
  update_subsystems = function()
    containers.updateSubsystems(containerState)
  end,
}

local function updateSelected(ids: { string })
  if table.find(ids, selection.SYSTEM) then
    apps.update(app)
  end

  flatpaks.update(flatpakState, ids)
  containers.update(containerState, ids)
end

local function onCommand(command: client.Command)
  local run = COMMANDS[command.op]

  if run then
    run()
  elseif command.op == "restart" or command.op == "back" then
    apps.restart(app)
  elseif command.op == "keep" then
    apps.keep(app)
  elseif command.op == "update_selected" then
    updateSelected(command.ids or {})
  elseif command.op == "update_app" then
    flatpaks.update(flatpakState, { command.value or "" })
  elseif command.op == "schedule" then
    apps.setSchedule(app, command.value or "")
  end
end

local function onPanel(isOpen: boolean?)
  if isOpen then
    containers.find(containerState)
  end
end

function update()
  apps.tick(app)
  flatpaks.tick(flatpakState)
  containers.tick(containerState)
  progress.tick(progressState, progress.sources(flatpakState.apps, containerState.list), apps.phase(app))

  if noctalia.nowMs() >= nextScan then
    nextScan = noctalia.nowMs() + CHECK_SCAN_MS
    apps.checkWhenDue(app)
    flatpaks.checkWhenDue(flatpakState)
  end
end

function onResume()
  nextScan = noctalia.nowMs() + FIRST_CHECK_MS
end

function onConfigChanged()
  apps.publish(app)
end

function onNotificationAction(_id: string, context: any)
  client.openPanel(if context == "restart" then "restart" else nil)
end

function onIpc(event: string)
  local run = COMMANDS[event]

  if run then
    run()
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.setUpdateInterval(TICK_MS)
noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
apps.publish(app)
flatpaks.publish(flatpakState)
apps.readSystem(app)
containers.find(containerState)
