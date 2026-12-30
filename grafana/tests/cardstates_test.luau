--!strict
-- The state of a card and whether it is loading come apart, in any order.

local testing = require("../../.tools/testing.luau")

local cardstates = require("../lib/cardstates.luau")
local keys = require("../lib/keys.luau")

local check = testing.check

local stored: { [string]: any } = { ["card.a"] = { status = "ok" }, [keys.LOADING] = { b = true } }
local watchers: { [string]: (any) -> () } = {}
local host = noctalia :: any

host.state = {
  get = function(key: string): any
    return stored[key]
  end,
  watch = function(key: string, callback: (any) -> ())
    watchers[key] = callback
  end,
}

local changes = 0

local states = cardstates.new(function()
  changes += 1
end)

local function isLoading(id: string): boolean?
  local state = states.byId[id]
  return if state then state.isLoading else nil
end

cardstates.follow(states, "a")
cardstates.follow(states, "b")
check("a card at rest", isLoading("a"), false)
check("a card without a state", isLoading("b"), nil)

watchers["card.b"]({ status = "idle" })
check("it was loading before its state came", isLoading("b"), true)
check("a new state is a change", changes, 1)

watchers[keys.LOADING]({ a = true, b = true })
check("a refresh keeps the state", { isLoading("a"), (states.byId.a :: any).status } :: any, { true, "ok" })
check("and is a change", changes, 2)

watchers[keys.LOADING]({ a = true, b = true, other = true })
check("another card is not", changes, 2)

watchers[keys.LOADING](nil)
check("all at rest", { isLoading("a"), isLoading("b") }, { false, false })

testing.finish()
