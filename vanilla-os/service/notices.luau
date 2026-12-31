--!strict
-- The notifications. The memory holds the last one about the system, so a restart of the shell or a failure that
-- VSO repeats every hour does not send it again.

local keys = require("../lib/keys.luau")
local problem = require("../lib/problem.luau")
local store = require("./store.luau")
local text = require("../ui/text.luau")

local FAILED = "failed"
local ACTION = "open"

local M = {}

-- The panel already shows what a notification would say.
local function isWanted(): boolean
  return noctalia.getConfig("notifications") ~= false and noctalia.state.get(keys.PANEL_OPEN) ~= true
end

local function once(memory: store.Memory, id: string): boolean
  if memory.notified == id then
    return false
  end

  memory.notified = id
  store.save(memory)

  return isWanted()
end

local function options(labelKey: string, context: string): NotifyOptions
  return {
    actions = { { id = "default", label = noctalia.tr(labelKey) }, { id = ACTION, label = noctalia.tr(labelKey) } },
    onAction = "onNotificationAction",
    context = context,
  }
end

function M.ready(memory: store.Memory, finishedAt: number)
  if once(memory, `ready:{finishedAt}`) then
    noctalia.notify(
      noctalia.tr("notify.ready"),
      noctalia.tr("notify.ready_detail"),
      options("action.restart", "restart")
    )
  end
end

function M.failed(memory: store.Memory, found: problem.Problem)
  if once(memory, FAILED) then
    noctalia.notifyError(noctalia.tr("phase.failed"), text.problem(found), options("action.details", ""))
  end
end

-- `what` is apps, container or subsystem, the only one with a name.
function M.other(what: string, found: problem.Problem, name: string?)
  if isWanted() then
    noctalia.notifyError(noctalia.tr(`{what}.failed`, { name = name or "" }), text.problem(found))
  end
end

return table.freeze(M)
