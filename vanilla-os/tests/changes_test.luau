--!strict

local testing = require("../../.tools/testing.luau")

local changes = require("../lib/changes.luau")
local progress = require("../lib/progress.luau")

local check = testing.check

-- As pterm renders it.
local OUTPUT = "\27[1;34mUpgraded:\27[0m\n \27[90m•\27[0m \27[39mcurl     '8.22.0-1' -> '8.23.0-1'\27[0m\n"
  .. " \27[90m•\27[0m \27[39mopenssl  '3.6.1' -> '3.6.2'\27[0m\n\27[1;31mRemoved:\27[0m\n"
  .. " • libold  '1.0' -> ''\n"
local list = changes.of(progress.clean(OUTPUT))

check("how many", #list, 3)
check("an upgrade", list[1], { kind = "upgraded", name = "curl", before = "8.22.0-1", after = "8.23.0-1" })
check(
  "one kind",
  changes.ofKind(list, "removed"),
  { { kind = "removed", name = "libold", before = "1.0", after = "" } }
)
check("nothing", changes.of({ "No update available." }), {})
testing.finish()
