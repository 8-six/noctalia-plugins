--!strict

local testing = require("../../.tools/testing.luau")

local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local selection = require("../lib/selection.luau")

local check = testing.check

local APPS: flatpak.Apps = {
  list = { { ref = "app/a", id = "a", name = "A", size = "" }, { ref = "app/b", id = "b", name = "B", size = "" } },
  isChecking = false,
  hasChecked = true,
  checkProblem = nil,
  updating = nil,
  problem = nil,
  failed = {},
}
local CONTAINERS = {
  container.new(container.VSO),
  container.new("apx-dev", { name = "Dev", stack = "arch", manager = "pacman" }),
}

local ids = selection.ids("available", APPS, CONTAINERS)
check("all there is", ids, { "system", "app/a", "app/b", "apx-vso-native", "apx-dev" })
check("a system without an update is not there", selection.ids("current", APPS, {}), { "app/a", "app/b" })
check("one that failed can be tried again", selection.ids("failed", nil, {}), { "system" })

local updating = table.clone(APPS)
updating.updating = { "app/a" }
CONTAINERS[1].isUpdating = true
check("what is under way has to end first", selection.ids("ready", updating, CONTAINERS), { "apx-dev" })

check("all but the containers from the start", selection.checked(ids, {}), { "system", "app/a", "app/b" })
check("one less", selection.checked(ids, selection.with({}, { "app/a" }, false)), { "system", "app/b" })
check("all of them", selection.checked(ids, selection.with({}, ids, true)), ids)
check("none", selection.checked(ids, selection.with({}, ids, false)), {})

testing.finish()
