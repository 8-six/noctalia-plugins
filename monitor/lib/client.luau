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

-- What a panel opens at: the details of a card or of an app.
export type Focus = { card: string?, app: string?, t: number? }

local ASK_MS = 5000 -- between two times that the launcher asks for the processes
local WITH_BOTH = "focus" -- a panel with details and with the list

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

-- The service publishes the processes only while somebody looks at them.
function M.askProcesses()
  local now = noctalia.nowMs()

  if now - (noctalia.state.get(keys.ASKED) or 0) >= ASK_MS then
    noctalia.state.set(keys.ASKED, now)
  end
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

-- Opens the panel of the settings at `focus`, or another one when that one cannot show it.
function M.show(focus: Focus)
  local wanted = tostring(noctalia.getConfig("layout") or WITH_BOTH)

  if wanted == "compact" or (focus.app and wanted == "graphs") then
    wanted = WITH_BOTH
  end

  noctalia.state.set(keys.FOCUS, { card = focus.card, app = focus.app, t = noctalia.nowMs() })

  -- An open one hears of it, and would close here.
  if noctalia.state.get(keys.PANEL_OPEN) ~= wanted then
    noctalia.togglePanel(keys.PANEL_PREFIX .. wanted)
  end
end

function M.focus(): Focus?
  return noctalia.state.get(keys.FOCUS)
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
