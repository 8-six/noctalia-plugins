--!strict
-- [[service]] The only entry that runs the tailscale program. It publishes the state of the network, and changes it for
-- the others.

local changes = require("./service/changes.luau")
local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local flow = require("./shared/flow.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local network = require("./lib/network.luau")
local programs = require("./service/programs.luau")
local reader = require("./service/reader.luau")
local session = require("./service/session.luau")
local transfers = require("./service/transfers.luau")

local PING_MS = 6000

-- The flag of `tailscale set` behind each choice.
local FLAGS: { [string]: string? } = {
  accept_routes = "--accept-routes",
  accept_dns = "--accept-dns",
  allow_lan = "--exit-node-allow-lan-access",
  block_incoming = "--shields-up",
}

local function deviceAt(address: string): network.Device?
  for _, devices in { session.current.devices, session.current.exits } do
    for _, device in devices do
      if device.address == address and address ~= "" then
        return device
      end
    end
  end

  return nil
end

local function ping(device: network.Device)
  session.current.pings[device.id] = { milliseconds = nil, relay = nil, isRunning = true }
  session.publish()

  local result = programs.run({ "tailscale", "ping", "--c=1", "--timeout=4s", device.address }, PING_MS)
  session.current.pings[device.id] = network.ping(result.stdout)
  session.publish()
end

-- The host takes a line for the shell here, so only a plain name gets into it. The parser of the list lets only digits
-- and dots into an address.
local function ssh(device: network.Device)
  local user = string.match(noctalia.getConfig("ssh_user") or "", "^[%w_][%w_%.%-]*$")

  noctalia.runInTerminal(if user then `ssh {user}@{device.address}` else `ssh {device.address}`)
end

local function refresh()
  reader.askChoices()
  reader.ask()
end

-- What is over leaves the panel.
local function dismiss()
  local transfer = session.current.transfer
  session.current.problem = nil

  if transfer and transfer.isSent then
    session.current.transfer = nil
  end

  session.publish()
end

local COMMANDS: { [string]: ((value: string) -> ())? } = {
  refresh = refresh,
  login = changes.login,
  allow = changes.allow,
  start = changes.startService,
  cancel = transfers.cancel,
  dismiss = dismiss,
  switch = changes.switch,
  -- With a flag, `up` wants every other choice that is not a default repeated, so it gets none.
  up = function()
    changes.change("up", nil, { "tailscale", "up" })
  end,
  down = function()
    changes.change("down", nil, { "tailscale", "down" })
  end,
}

-- `address` has to be of a device on the list.
local function onDevice(op: string, address: string, path: string?)
  local device = deviceAt(address)

  if op == "exit" and (device or address == "") then
    changes.change(op, address, { "tailscale", "set", `--exit-node={address}` })
  elseif op == "ping" and device then
    flow.run(function()
      ping(device)
    end)
  elseif op == "ssh" and device then
    ssh(device)
  elseif op == "send" and device and path then
    flow.run(function()
      transfers.send(device, path)
    end)
  end
end

local function onCommand(command: client.Command)
  local op, value = command.op, command.value or ""
  local run, flag = COMMANDS[op], FLAGS[op]

  if run then
    run(value)
  elseif flag then
    changes.change(op, value, { "tailscale", "set", `{flag}={value == "true"}` })
  else
    onDevice(op, value, command.path)
  end
end

local function onPanel(isOpen: boolean?)
  session.isPanelOpen = isOpen == true

  if session.isPanelOpen then
    session.current.pings = {}
    reader.askChoices()
    reader.restart()
  else
    dismiss()
  end
end

function update()
  clock.tick()
end

function onResume()
  reader.restart()
end

-- `noctalia msg plugin 8-six/tailscale:service all up`, `down` or `refresh`.
function onIpc(event: string)
  if event == "up" or event == "down" or event == "refresh" then
    client.send(event)
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
session.publish()
reader.follow()
refresh()
