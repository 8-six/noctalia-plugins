--!strict
-- What the user can do in each phase, for the panel and the launcher alike.

local snapshot = require("./snapshot.luau")

export type Action =
  "check"
  | "update"
  | "update_all" -- the system and the apps
  | "cancel"
  | "restart"
  | "back" -- restart to choose the previous version in the boot menu
  | "keep" -- make the previous version, already running, the one that starts

export type Confirmation = "restart" | "back" | "keep"

local ACTIONS: { [snapshot.Phase]: { Action } } = {
  unsupported = {},
  unknown = { "check", "back" },
  current = { "check", "back" },
  available = { "update", "check", "back" },
  downloading = { "cancel" },
  installing = {},
  stopping = {},
  ready = { "restart" },
  failed = { "update", "check", "back" },
  previous = { "keep", "restart" },
  switching = {},
}

local CONFIRMATIONS: { [Action]: Confirmation? } = { restart = "restart", back = "back", keep = "keep" }

local M = {}

function M.list(phase: snapshot.Phase): { Action }
  return ACTIONS[phase]
end

function M.has(phase: snapshot.Phase, action: Action): boolean
  return table.find(ACTIONS[phase], action) ~= nil
end

-- The one that comes next, for the main button. Its button stays, without use, while it cannot run.
function M.main(phase: snapshot.Phase, hasApps: boolean): Action?
  if phase == "ready" then
    return "restart"
  elseif phase == "downloading" or phase == "installing" or phase == "stopping" then
    return "cancel"
  elseif phase == "failed" then
    return "update"
  elseif hasApps then
    return "update_all"
  elseif phase == "available" then
    return "update"
  end

  return if phase == "unknown" then "check" else nil
end

-- The confirmation an action needs, or nil when it runs at once.
function M.confirmation(action: Action): Confirmation?
  return CONFIRMATIONS[action]
end

return table.freeze(M)
