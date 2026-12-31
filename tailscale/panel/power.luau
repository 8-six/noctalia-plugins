--!strict
-- Connecting and disconnecting this computer.

local network = require("../lib/network.luau")
local views = require("./view.luau")

local M = {}

function M.isOn(current: network.Network): boolean
  if current.busy == "up" or current.busy == "down" then
    return current.busy == "up"
  end

  return current.state == "running" or current.state == "starting"
end

function M.toggle(view: views.View)
  if view.network.busy == nil then
    view.handlers.send(if M.isOn(view.network) then "down" else "up")
  end
end

return table.freeze(M)
