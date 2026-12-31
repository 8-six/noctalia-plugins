--!strict
-- Reads how the updates go, once a second and only while the panel shows it.

local container = require("../lib/container.luau")
local files = require("./files.luau")
local flatpak = require("../lib/flatpak.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")
local progress = require("../lib/progress.luau")
local snapshot = require("../lib/snapshot.luau")

-- What is read: the output of the job `name`, for `id` in the published logs.
export type Source = { id: string, name: string, isRunning: boolean }

export type State = { read: string, isReading: boolean }

local BYTES = "--bytes=32768" -- all the bars of an image with many layers, drawn once
local MAX_LINES = 60
local STAGE = "%[Stage %d+%]"
local TIMEOUT_MS = 5000

local M = {}

function M.new(): State
  return { read = "", isReading = false }
end

local function publish(contents: { [string]: string? }, sources: { Source }, logs: { string }, isRunning: boolean)
  local output = contents[jobs.output("update") or ""] or ""
  local log = ""

  for i = #logs, 1, -1 do
    local content = contents[logs[i]] or ""

    if string.find(content, STAGE) then
      log = content
    end
  end

  local lines: { [string]: { string }? } = {}

  for _, source in sources do
    local content = contents[jobs.output(source.name) or ""]

    if content then
      lines[source.id] = progress.last(progress.clean(content), MAX_LINES)
    end
  end

  local published: keys.Progress = { system = progress.system(output, log, isRunning), logs = lines }
  noctalia.state.set(keys.PROGRESS, published)
end

function M.sources(apps: flatpak.Apps?, containers: { container.Container }): { Source }
  local sources: { Source } = {}

  if apps and (apps.updating or flatpak.hasFailed(apps)) then
    table.insert(sources, { id = "apps", name = "flatpak", isRunning = apps.updating ~= nil })
  end

  for _, current in containers do
    if current.isUpdating or current.result then
      table.insert(sources, { id = current.id, name = `container.{current.id}`, isRunning = current.isUpdating })
    end
  end

  return sources
end

-- What has ended is read once more, for its last lines.
local function mustRead(state: State, sources: { Source }, phase: snapshot.Phase): boolean
  local isRunning = snapshot.isBusy(phase)
  local read: string = phase

  for _, source in sources do
    isRunning = isRunning or source.isRunning
    read ..= `|{source.id}:{source.isRunning}`
  end

  if state.read == read and not isRunning then
    return false
  end

  state.read = read
  return #sources > 0 or isRunning or phase == "ready" or phase == "failed"
end

function M.tick(state: State, sources: { Source }, phase: snapshot.Phase)
  if noctalia.state.get(keys.PANEL_OPEN) ~= true then
    state.read = ""
    return
  elseif state.isReading or not mustRead(state, sources, phase) then
    return
  end

  local logs = files.logs()
  local command = { "tail", "--verbose", BYTES }
  table.move(logs, 1, #logs, #command + 1, command)

  -- The output of an earlier update says nothing about one that VSO started.
  if jobs.isRunning("update") or not snapshot.isBusy(phase) then
    table.insert(command, jobs.output("update") :: any)
  end

  for _, source in sources do
    table.insert(command, jobs.output(source.name) :: any)
  end

  -- It fails when one of the files is not there yet, and prints the others.
  state.isReading = noctalia.runAsync(command, function(result)
    state.isReading = false
    publish(progress.byPath(result.stdout), sources, logs, snapshot.isBusy(phase))
  end, TIMEOUT_MS)
end

return table.freeze(M)
