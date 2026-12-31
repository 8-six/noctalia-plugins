--!strict
-- How an entry reads the network the service published, and asks for a change.

local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local network = require("./network.luau")

export type Op =
  "refresh"
  | "up"
  | "down"
  | "login"
  | "exit" -- to an address, or to none with ""
  | "ping"
  | "ssh"
  | "send" -- the file at `path`, to an address
  | "cancel" -- the file
  | "switch" -- to the id of an account
  | "allow" -- to change Tailscale, through polkit; what was refused runs again
  | "start" -- the service of Tailscale, through polkit
  | "dismiss" -- the last problem, or the file that was sent
  | "accept_routes" -- these take "true" or "false"
  | "accept_dns"
  | "allow_lan"
  | "block_incoming"

export type Command = { op: Op, value: string?, path: string?, t: number }
export type View = { device: string, t: number } -- the id of a device

local M = {}

-- nil until the service has published for the first time.
function M.network(): network.Network?
  return mirror.get(keys.NETWORK)
end

function M.send(op: Op, value: string?, path: string?)
  local command: Command = { op = op, value = value, path = path, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

-- With a device, an open panel changes to its page instead of closing.
function M.openPanel(device: string?)
  if device then
    local request: View = { device = device, t = noctalia.nowMs() }
    noctalia.state.set(keys.PANEL_VIEW, request)
  end

  if noctalia.state.get(keys.PANEL_OPEN) ~= true then
    noctalia.togglePanel(keys.PANEL_ID)
  end
end

return table.freeze(M)
