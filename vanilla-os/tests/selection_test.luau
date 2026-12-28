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
  hasCheckFailed = false,
  updating = nil,
  hasUpdateFailed = false,
}
local PACKAGES: container.Container = { isUpdating = false }

local ids = selection.ids("available", APPS, PACKAGES)
check("the system, the apps and the packages", ids, { "system", "app/a", "app/b", "packages" })
check("a system without an update is not there", selection.ids("current", APPS, nil), { "app/a", "app/b" })
check("one that failed can be tried again", selection.ids("failed", nil, nil), { "system" })

local updating = table.clone(APPS)
updating.updating = { "app/a" }
check("the apps wait for the ones under way", selection.ids("ready", updating, PACKAGES), { "packages" })

check("all but the packages from the start", selection.checked(ids, {}), { "system", "app/a", "app/b" })
check("one less", selection.checked(ids, selection.with({}, { "app/a" }, false)), { "system", "app/b" })
check("all of them", selection.checked(ids, selection.with({}, ids, true)), ids)
check("none", selection.checked(ids, selection.with({}, ids, false)), {})

testing.finish()
