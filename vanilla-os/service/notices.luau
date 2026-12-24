--!strict
-- The two notifications. The memory holds the last one, so a restart of the shell or a failure that
-- VSO repeats every hour does not send it again.

local keys = require("../lib/keys.luau")
local store = require("./store.luau")

local FAILED = "failed"
local ACTION = "open"

local M = { ACTION = ACTION }

local function once(memory: store.Memory, id: string): boolean
  if memory.notified == id then
    return false
  end

  memory.notified = id
  store.save(memory)

  -- The panel already shows it.
  return noctalia.getConfig("notifications") ~= false and noctalia.state.get(keys.PANEL_OPEN) ~= true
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

function M.failed(memory: store.Memory)
  if once(memory, FAILED) then
    noctalia.notifyError(
      noctalia.tr("phase.failed"),
      noctalia.tr("notify.failed_detail"),
      options("action.details", "")
    )
  end
end

return table.freeze(M)
