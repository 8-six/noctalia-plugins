--!strict
-- How the widget and the panel read what the service publishes, and how the panel asks it to end processes.

local histories = require("./history.luau")
local keys = require("./keys.luau")
local mirror = require("../shared/mirror.luau")
local process = require("./process.luau")
local rows = require("./rows.luau")
local sample = require("./sample.luau")

export type Signal = "TERM" | "KILL"
export type Target = { pid: number, start: string }
export type Command = { targets: { Target }, name: string, signal: Signal, t: number }

local M = {}

-- nil until the service has published for the first time.
function M.snapshot(): sample.Snapshot?
  return mirror.get(keys.SNAPSHOT)
end

function M.history(): histories.History
  local history = histories.new()

  -- A version before this one kept fewer of them.
  for name, values in noctalia.state.get(keys.HISTORY) or {} do
    (history :: any)[name] = values
  end

  return history
end

function M.processes(): { process.Process }
  return noctalia.state.get(keys.PROCESSES) or {}
end

-- Paths of images. An app without one is not in it.
function M.icons(): { [string]: string? }
  return noctalia.state.get(keys.ICONS) or {}
end

-- One panel can open before the last one says that it closed, so a panel only takes back its own id.
function M.setPanelOpen(id: string, isOpen: boolean)
  if isOpen then
    noctalia.state.set(keys.PANEL_OPEN, id)
  elseif noctalia.state.get(keys.PANEL_OPEN) == id then
    noctalia.state.set(keys.PANEL_OPEN, "")
  end
end

function M.isPanelOpen(): boolean
  return (noctalia.state.get(keys.PANEL_OPEN) or "") ~= ""
end

function M.finish(row: rows.Row, signal: Signal)
  local targets: { Target } = {}

  for i, current in row.processes do
    targets[i] = { pid = current.pid, start = current.start }
  end

  local command: Command = { targets = targets, name = row.name, signal = signal, t = noctalia.nowMs() }
  noctalia.state.set(keys.COMMAND, command)
end

return table.freeze(M)
