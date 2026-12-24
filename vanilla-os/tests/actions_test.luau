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

check("one button for the system and the apps", actions.main("available", true), "update_all")
check("without apps it is the system's", actions.main("available", false), "update")
check("the apps alone have it too", actions.main("current", true), "update_all")
check("a restart comes before the apps", actions.main("ready", true), "restart")
check("nothing to do, no button", actions.main("current", false), nil)

testing.finish()
