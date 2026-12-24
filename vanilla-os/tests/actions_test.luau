--!strict

local testing = require("../../.tools/testing.luau")

local actions = require("../lib/actions.luau")

local check = testing.check

check("a download can be cancelled", actions.has("downloading", "cancel"), true)
check("an installation cannot", actions.has("installing", "cancel"), false)
check("nothing starts while a version waits for the restart", actions.list("ready"), { "restart" })
check("going back asks first", actions.confirmation("back"), "back")
check("keeping a version asks first", actions.confirmation("keep"), "keep")
check("an update does not ask", actions.confirmation("update"), nil)

testing.finish()
