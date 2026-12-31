--!strict
-- What a session with headphones stands on: how to wait, and when to give up.

local flow = require("../shared/flow.luau")

-- Why a session ends or a setting is not taken. They are thrown, since they end everything in between.
export type Reason = "closed" | "silent" | "refused" | "wrong_model" | "not_found"

-- `isWanted` says whether the headphones are here and the controls are ours. `event` fires on whatever happens.
export type Context = { event: flow.Event, isWanted: () -> boolean, onState: () -> () }

local REASONS = { closed = true, silent = true, refused = true, wrong_model = true, not_found = true }

local M = {}

function M.fail(reason: Reason): never
  error(reason, 0)
end

-- The reason of an error, or nil for a mistake in the code.
function M.reasonOf(problem: any): Reason?
  return if REASONS[problem] then problem else nil
end

-- Waits until the condition is met. Says whether that was in time, and throws `closed` as soon as nobody wants it.
function M.till(context: Context, isMet: () -> boolean, ms: number, isOpen: (() -> boolean)?): boolean
  local function isOver(): boolean
    return not context.isWanted() or (isOpen ~= nil and not isOpen())
  end

  local isInTime = flow.till(context.event, function()
    return isOver() or isMet()
  end, ms)

  if isOver() then
    M.fail("closed")
  end

  return isInTime
end

function M.pause(context: Context, ms: number, isOpen: (() -> boolean)?)
  M.till(context, function()
    return false
  end, ms, isOpen)
end

return table.freeze(M)
