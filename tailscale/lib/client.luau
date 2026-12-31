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
  | "accept_routes" -- these take "true" or "false"
  | "accept_dns"
  | "allow_lan"
  | "block_incoming"

export type Command = { op: Op, value: string?, t: number }

local M = {}

-- nil until the service has published for the first time.
function M.network(): network.Network?
  return mirror.get(keys.NETWORK)
end

function M.send(op: Op, value: string?)
  local command: Command = { op = op, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

return table.freeze(M)
