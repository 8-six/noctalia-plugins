--!strict

local testing = require("../../.tools/testing.luau")

local changes = require("../lib/changes.luau")
local progress = require("../lib/progress.luau")

local check = testing.check

-- As lib/shell.luau passes it on.
local OUTPUT = " INFO  There is an update for your system.\nUpgraded:\ncurl\t8.22.0-1\t8.23.0-1\nopenssl\t3.6.1\t3.6.2\n"
  .. "Removed:\nlibold\t1.0\t\n"
local list = changes.of(progress.lines(OUTPUT))

check("how many", #list, 3)
check("an upgrade", list[1], { kind = "upgraded", name = "curl", before = "8.22.0-1", after = "8.23.0-1" })
check(
  "one kind",
  changes.ofKind(list, "removed"),
  { { kind = "removed", name = "libold", before = "1.0", after = "" } }
)
check("nothing", changes.of({ "No update available." }), {})
testing.finish()
