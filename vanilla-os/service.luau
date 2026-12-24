--!strict
-- [[service]] The only entry that talks to ABRoot. It watches ABRoot's files, runs the commands and
-- publishes one snapshot for the other entries.

local apps = require("./service/app.luau")
local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")

local TICK_MS = 1000
local FIRST_CHECK_MS = 30000 -- leaves the login and the network alone
local CHECK_SCAN_MS = 60000

local app = apps.new()
local nextScan = noctalia.nowMs() + FIRST_CHECK_MS

-- Also `noctalia msg plugin 8-six/vanilla-os:service all <check | update | cancel>`.
local COMMANDS: { [string]: (() -> ())? } = {
  check = function()
    apps.check(app)
  end,
  update = function()
    apps.update(app)
  end,
  cancel = function()
    apps.cancel(app)
  end,
}

local function onCommand(command: client.Command)
  local run = COMMANDS[command.op]

  if run then
    run()
  elseif command.op == "restart" or command.op == "back" then
    apps.restart(app)
  elseif command.op == "keep" then
    apps.keep(app)
  elseif command.op == "schedule" then
    apps.setSchedule(app, command.value or "")
  end
end

function update()
  apps.tick(app)

  if noctalia.nowMs() >= nextScan then
    nextScan = noctalia.nowMs() + CHECK_SCAN_MS
    apps.checkWhenDue(app)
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
    noctalia.log(`vanilla-os: unknown event {event}`)
  end
end

noctalia.setUpdateInterval(TICK_MS)
noctalia.state.watch(keys.COMMAND, onCommand)
apps.publish(app)
apps.readSystem(app)
