--!strict
-- The small pure helpers.

local testing = require("../../.tools/testing.luau")

local util = require("../lib/util.luau")

local check = testing.check

check("duration", util.parseDuration("1h"), 3600)
check("duration ms", util.parseDuration("500ms"), 0.5)
check("formatDuration", util.formatDuration(300), "5m")
check("deepEqual", util.deepEqual({ a = { 1, 2 } }, { a = { 1, 2 } }), true)
check("deepEqual diff", util.deepEqual({ a = 1 }, { a = 1, b = 2 }), false)
check("hash stable", util.hash("abc"), util.hash("abc"))
check("hash len", #util.hash("abc"), 8)
check("split", util.split("a,b,,c", ","), { "a", "b", "", "c" })
check("trim", util.trim("  a b "), "a b")
check("shorten keeps characters whole", util.shorten("ááá", 3), "á…")
check("newId avoids taken", #util.newId("c-", {}), 8)

testing.finish()
