--!strict
-- [[service]] The only entry that talks to headphonesd. It publishes the headphones and changes their settings.

local alerts = require("./service/alerts.luau")
local changes = require("./lib/changes.luau")
local client = require("./lib/client.luau")
local headset = require("./lib/headset.luau")
local keys = require("./lib/keys.luau")
local noise = require("./lib/noise.luau")
local program = require("./service/program.luau")

local TICK_MS = 1000

local runner: program.Runner
local said: alerts.Said = {}
local lastCancelling: { [string]: headset.Noise? } = {} -- by address

local function publish()
  for _, current in runner.headsets do
    local mode = current.state.noise

    if mode and mode.mode == "anc" then
      lastCancelling[current.address] = mode
    end
  end

  local snapshot: client.Snapshot = {
    program = runner.program,
    step = runner.step,
    hasInstallFailed = runner.hasInstallFailed,
    headsets = changes.applied(runner.changes, runner.headsets),
    refused = runner.refused,
  }
  noctalia.state.set(keys.SNAPSHOT, snapshot)
  alerts.check(said, runner.headsets)
end

runner = program.new(publish)

local function set(address: string, key: string, value: any)
  program.set(runner, address, key, if key == "noise" then noise.withScene(value, lastCancelling[address]) else value)
end

local function onCommand(command: client.Command)
  if command.action == "install" then
    program.install(runner)
  elseif command.address and command.action == "set" and command.key then
    set(command.address, command.key, command.value)
  elseif command.address then
    program.act(runner, command.address, command.action)
  end
end

function update()
  program.tick(runner)
end

function onConfigChanged()
  alerts.check(said, runner.headsets)
end

-- `noctalia msg plugin 8-six/headphones:service all noise next`, for a shortcut of the compositor.
function onIpc(event: string, payload: string?)
  local current = headset.pick(client.snapshot().headsets)

  if current == nil then
    return
  end

  if event == "release" or event == "resume" then
    program.act(runner, current.address, event)
  elseif event == "noise" and current.state.noise then
    local mode = if payload == "next" then noise.next(current.state.noise.mode) else payload

    if mode and noise.isMode(mode) then
      set(current.address, "noise", { mode = mode })
    end
  end
end

noctalia.setUpdateInterval(TICK_MS)
noctalia.state.watch(keys.COMMAND, onCommand)
publish()
program.tick(runner)
