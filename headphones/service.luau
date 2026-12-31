--!strict
-- [[service]] The only entry that talks to the headphones, through BlueZ. It publishes them and changes their settings.

local alerts = require("./service/alerts.luau")
local bus = require("./service/bus.luau")
local client = require("./lib/client.luau")
local clock = require("./service/clock.luau")
local gatt = require("./service/gatt.luau")
local headset = require("./lib/headset.luau")
local keeper = require("./service/keeper.luau")
local keys = require("./lib/keys.luau")
local noise = require("./lib/noise.luau")
local tree = require("./lib/tree.luau")

local PUBLISH_MS = 30 -- several changes at once are shown together
local TOOLS = { "gdbus", "bluetoothctl" }

local keepers: { [string]: keeper.Keeper? } = {} -- by the path of the audio side
local said: alerts.Said = {}
local lastCancelling: { [string]: headset.Noise? } = {} -- by address
local missing: { string } = {}
local published = ""
local isDue = false

local function list(): { headset.Headset }
  local headsets: { headset.Headset } = {}

  for _, path in tree.paired(bus.tree()) do
    local known = keepers[path]

    if known then
      table.insert(headsets, keeper.describe(known))
    end
  end

  return headsets
end

local function publish()
  isDue = false

  local headsets = list()

  for _, current in headsets do
    local mode = current.state.noise

    if mode and mode.mode == "anc" then
      lastCancelling[current.address] = mode
    end
  end

  local snapshot: client.Snapshot = {
    program = if #missing > 0 then "missing" else bus.status(),
    missing = missing,
    headsets = headsets,
  }
  local encoded = noctalia.json.encode(snapshot) or ""

  if encoded ~= published then
    published = encoded
    noctalia.state.set(keys.SNAPSHOT, snapshot)
    alerts.check(said, headsets)
  end
end

local function publishSoon()
  if not isDue then
    isDue = true
    clock.after(PUBLISH_MS, publish)
  end
end

-- One keeper for each pair that BlueZ knows.
local function onBus()
  local paired: { [string]: boolean? } = {}

  for _, path in tree.paired(bus.tree()) do
    local model = keeper.modelOf(bus.get(path, tree.DEVICE, "Name"))

    if model then
      paired[path] = true
      keepers[path] = keepers[path] or keeper.new(path, model, publishSoon)
    end
  end

  for path, known in table.clone(keepers) do
    if known and paired[path] then
      keeper.notice(known)
    elseif known then
      keepers[path] = nil
      keeper.remove(known)
    end
  end

  publishSoon()
end

local function find(address: string): keeper.Keeper?
  for path, known in keepers do
    if bus.get(path, tree.DEVICE, "Address") == address then
      return known
    end
  end

  return nil
end

local function act(address: string, action: client.Action, key: string?, value: any)
  local known = find(address)

  if known == nil then
    return
  elseif action == "release" then
    keeper.release(known)
  elseif action == "resume" then
    keeper.resume(known)
  elseif key then
    keeper.set(known, key, if key == "noise" then noise.withScene(value, lastCancelling[address]) else value)
  end
end

local function start()
  missing = {}

  for _, tool in TOOLS do
    if not noctalia.commandExists(tool) then
      table.insert(missing, tool)
    end
  end

  if #missing == 0 then
    bus.start(onBus)
  end

  publish()
end

function update()
  clock.tick()
end

function onExit()
  gatt.abandon()
end

function onConfigChanged()
  alerts.check(said, list())
end

-- `noctalia msg plugin 8-six/headphones:service all noise next`, for a shortcut of the compositor.
function onIpc(event: string, payload: string?)
  local current = headset.pick(client.snapshot().headsets)

  if current == nil then
    return
  end

  if event == "release" or event == "resume" then
    act(current.address, event)
  elseif event == "noise" and current.state.noise then
    local mode = if payload == "next" then noise.next(current.state.noise.mode) else payload

    if mode and noise.isMode(mode) then
      act(current.address, "set", "noise", { mode = mode })
    end
  end
end

noctalia.state.watch(keys.COMMAND, function(command: client.Command)
  if command.action == "retry" then
    if #missing > 0 then
      start()
    end
  elseif command.address then
    act(command.address, command.action, command.key, command.value)
  end
end)
start()
