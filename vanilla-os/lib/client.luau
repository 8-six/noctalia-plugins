--!strict
-- How an entry reads the service's snapshot, asks it to act and brings up the panel.

local actions = require("./actions.luau")
local changes = require("./changes.luau")
local container = require("./container.luau")
local flatpak = require("./flatpak.luau")
local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local snapshot = require("./snapshot.luau")

export type Command = { op: string, value: string?, ids: { string }?, t: number }
export type View = { view: actions.Confirmation, t: number }

local M = {}

-- nil until the service has published for the first time.
function M.snapshot(): snapshot.Snapshot?
  return mirror.get(keys.SNAPSHOT)
end

function M.apps(): flatpak.Apps?
  return mirror.get(keys.APPS)
end

function M.containers(): { container.Container }
  return mirror.get(keys.CONTAINERS) or {}
end

function M.progress(): keys.Progress
  return mirror.get(keys.PROGRESS) or { system = nil, logs = {} }
end

function M.changes(): { changes.Change }
  return mirror.get(keys.CHANGES) or {}
end

function M.send(op: string, value: string?)
  local command: Command = { op = op, value = value, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

-- `ids` are of lib/selection.luau.
function M.update(ids: { string })
  local command: Command = { op = "update_selected", ids = ids, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

-- `view` is a confirmation to start with. An open panel changes to it instead of closing.
function M.openPanel(view: actions.Confirmation?)
  if view then
    local request: View = { view = view, t = noctalia.nowMs() }
    noctalia.state.set(keys.PANEL_VIEW, request)
  end

  if noctalia.state.get(keys.PANEL_OPEN) ~= true then
    noctalia.togglePanel(keys.PANEL_ID)
  end
end

return table.freeze(M)
