--!strict

local testing = require("../../.tools/testing.luau")

local columns = require("../lib/columns.luau")

local check = testing.check

local WIDTHS: { [string]: number } = { pid = 50, user = 60, threads = 70, memory = 80, cpu = 100 }

local function widthOf(id: columns.Id): number
  return WIDTHS[id]
end

check("no file, no choice", columns.normalize(nil), nil)

local read = columns.normalize({ order = { "cpu", "size", "cpu", "pid" }, hidden = { user = true, threads = "yes" } })
check("a file with less has every column once", read, {
  order = { "cpu", "pid", "user", "threads", "memory" },
  hidden = { user = true },
})

local usual = columns.usual({ "threads" })
check("a hidden column is not shown", columns.shown(usual), { "pid", "user", "memory", "cpu" })
check(
  "toggling shows it",
  columns.shown(columns.toggled(usual, "threads")),
  { "pid", "user", "threads", "memory", "cpu" }
)
check("toggling leaves the choice alone", usual.hidden, { threads = true })

check("all of them fit", #columns.fitting(columns.IDS, widthOf, 360), 5)
check("the threads go first", columns.fitting(columns.IDS, widthOf, 359), { "pid", "user", "memory", "cpu" })
check("the order stays when some go", columns.fitting({ "cpu", "user", "memory" }, widthOf, 200), { "cpu", "memory" })

check("a column moves to the start", columns.moved({ "pid", "user", "cpu" }, "cpu", 1), { "cpu", "pid", "user" })
check("an index past the end is the end", columns.moved({ "pid", "user", "cpu" }, "pid", 9), { "user", "cpu", "pid" })
check(
  "a hidden column keeps its place",
  columns.reordered(usual, { "cpu", "pid", "user", "memory" }).order,
  { "cpu", "pid", "threads", "user", "memory" }
)

-- Without `memory`, the others are at 0 to 50, 50 to 110 and 110 to 210.
local ids: { columns.Id } = { "pid", "user", "memory", "cpu" }
check("before the first", columns.indexAt(ids, "memory", widthOf, -20), 1)
check("not yet past a middle", columns.indexAt(ids, "memory", widthOf, 80), 2)
check("past a middle", columns.indexAt(ids, "memory", widthOf, 81), 3)
check("after the last", columns.indexAt(ids, "memory", widthOf, 400), 4)

testing.finish()
