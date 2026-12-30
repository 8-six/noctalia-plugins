--!strict
-- The VSO half of the service: whether the container exists, and updating the packages in it.

local container = require("../lib/container.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local notices = require("./notices.luau")

export type State = { container: container.Container? }

local JOB = "container"
local COMMAND_TIMEOUT_MS = 60000

local M = {}

function M.new(): State
  return { container = nil }
end

local function publish(state: State)
  noctalia.state.set(keys.CONTAINER, state.container)
end

function M.find(state: State)
  if not (noctalia.commandExists("vso") and noctalia.commandExists("podman")) then
    return
  end

  noctalia.runAsync(container.EXISTS, function(result)
    if result.exitCode == 0 and state.container == nil then
      state.container = { isUpdating = false, result = nil, endedAt = nil }
      publish(state)
    end
  end, COMMAND_TIMEOUT_MS)
end

function M.update(state: State)
  local current = state.container

  if current and not current.isUpdating and jobs.start(JOB, container.UPDATE) then
    current.isUpdating, current.result = true, nil
    publish(state)
  end
end

function M.tick(state: State)
  local current = state.container
  local result = if current then jobs.take(JOB) else nil

  if current == nil or result == nil then
    return
  end

  current.isUpdating, current.result = false, if result.exitCode == 0 then "updated" else "failed"
  current.endedAt = noctalia.nowMs()

  if current.result == "failed" then
    log.warn(`the container update ended with {result.exitCode}: {noctalia.string.trim(result.output)}`)
    notices.other("container")
  end

  publish(state)
end

return table.freeze(M)
