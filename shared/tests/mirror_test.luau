--!strict
-- The kept values follow noctalia.state, without asking for a copy each time.

local testing = require("../../.tools/testing.luau")

local mirror = require("../mirror.luau")

local check = testing.check

local stored: { [string]: any } = { first = 1 }
local watchers: { [string]: (any) -> () } = {}
local copies = 0
local host = noctalia :: any

host.state = {
  get = function(key: string): any
    copies += 1
    return stored[key]
  end,
  watch = function(key: string, callback: (any) -> ())
    watchers[key] = callback
  end,
}

check("the value that was there", mirror.get("first"), 1)
check("the same one again", { mirror.get("first"), copies }, { 1, 1 })

local seen: { any } = {}

mirror.watch("first", function()
  table.insert(seen, mirror.get("first"))
end)
watchers.first(2)
check("a listener reads the new value", seen, { 2 })
check("no more copies", copies, 1)
watchers.first(nil)
check("a value can go away", mirror.get("first"), nil)

testing.finish()
