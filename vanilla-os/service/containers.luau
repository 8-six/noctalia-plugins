--!strict
-- The part of the service about containers: which ones exist, and updating the packages in them.

local container = require("../lib/container.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local notices = require("./notices.luau")

-- `vso` and `subsystems` are what the last answers had, nil before the first.
export type State = {
  list: { container.Container },
  vso: { container.Container }?,
  subsystems: { container.Container }?,
}

local COMMAND_TIMEOUT_MS = 60000

local M = {}

function M.new(): State
  return { list = {}, vso = nil, subsystems = nil }
end

local function publish(state: State)
  noctalia.state.set(keys.CONTAINERS, state.list)
end

local function job(id: string): string
  return `container.{id}`
end

local function merge(state: State)
  local found = table.clone(state.vso or {})
  local subsystems = state.subsystems or {}
  table.move(subsystems, 1, #subsystems, #found + 1, found)

  state.list = container.merged(state.list, found)

  for _, current in state.list do
    current.isUpdating = current.isUpdating or jobs.isRunning(job(current.id))
  end

  publish(state)
end

-- They come and go while the shell runs, and nothing says when.
function M.find(state: State)
  if noctalia.commandExists("vso") and noctalia.commandExists("podman") then
    noctalia.runAsync(container.EXISTS, function(result)
      state.vso = if result.exitCode == 0 then { container.new(container.VSO) } else {}
      merge(state)
    end, COMMAND_TIMEOUT_MS)
  end

  if noctalia.commandExists("apx") then
    noctalia.runAsync(container.SUBSYSTEMS, function(result)
      local list = if result.exitCode == 0 then container.subsystems(noctalia.json.decode(result.stdout)) else nil

      if list then
        state.subsystems = list
        merge(state)
      else
        log.warn(`apx did not list the subsystems: {noctalia.string.trim(result.stderr)}`)
      end
    end, COMMAND_TIMEOUT_MS)
  end
end

-- `ids` can have those of other things.
function M.update(state: State, ids: { string })
  for _, current in state.list do
    if
      table.find(ids, current.id)
      and not current.isUpdating
      and jobs.start(job(current.id), container.update(current))
    then
      current.isUpdating, current.result, current.problem = true, nil, nil
    end
  end

  publish(state)
end

function M.updateSubsystems(state: State)
  local ids: { string } = {}

  for _, current in state.list do
    if current.subsystem then
      table.insert(ids, current.id)
    end
  end

  M.update(state, ids)
end

local function finish(current: container.Container, result: jobs.Result)
  local found = container.problem(result.exitCode, result.output)
  current.isUpdating, current.problem, current.result = false, found, if found then "failed" else "updated"
  current.endedAt = noctalia.nowMs()

  if found then
    log.warn(`the update of {current.id} ended with {result.exitCode}: {noctalia.string.trim(result.output)}`)

    if current.subsystem then
      notices.other("subsystem", found, current.subsystem.name)
    else
      notices.other("container", found)
    end
  end
end

function M.tick(state: State)
  local hasEnded = false

  for _, current in state.list do
    local result = jobs.take(job(current.id))

    if result then
      finish(current, result)
      hasEnded = true
    end
  end

  -- One that is gone stayed in the list only for its update.
  if hasEnded then
    M.find(state)
    publish(state)
  end
end

return table.freeze(M)
