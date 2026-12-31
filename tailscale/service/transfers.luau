--!strict
-- Sends a file to another device with Taildrop, for as long as that takes.

local changes = require("./changes.luau")
local files = require("../lib/files.luau")
local network = require("../lib/network.luau")
local program = require("../shared/program.luau")
local session = require("./session.luau")

local running: program.Program? = nil
local isCancelled = false

local M = {}

local function tell(sent: network.Transfer)
  if not session.isPanelOpen and noctalia.getConfig("notifications") ~= false then
    noctalia.notify(noctalia.tr("send.done"), noctalia.tr("send.what", { file = sent.file, name = sent.device }))
  end
end

local function problemOf(output: string): network.Problem
  local found = network.problem(output)

  return if found.cause == "denied" then found else { cause = "send", line = found.line }
end

-- From a coroutine. One at a time.
function M.send(device: network.Device, path: string)
  if session.current.transfer and not session.current.transfer.isSent then
    return
  end

  local transfer: network.Transfer = { device = device.name, file = files.name(path), isSent = false }
  session.current.transfer, session.current.problem = transfer, nil
  isCancelled = false
  session.publish()

  local code, said = changes.follow({ "tailscale", "file", "cp", path, `{device.address}:` }, function(started)
    running = started
  end)
  running = nil

  if code == 0 then
    transfer.isSent = true
    session.current.transfer = transfer -- the state may be another one by now
    tell(transfer)
  else
    session.current.transfer = nil

    if not isCancelled then
      changes.refuse("send", problemOf(said), function()
        M.send(device, path)
      end)
    end
  end

  session.publish()
end

function M.cancel()
  if running then
    isCancelled = true
    program.stop(running)
  end
end

return table.freeze(M)
