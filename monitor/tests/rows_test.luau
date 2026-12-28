--!strict

local testing = require("../../.tools/testing.luau")

local process = require("../lib/process.luau")
local rows = require("../lib/rows.luau")

local check = testing.check

local function running(pid: number, name: string, app: string, cpu: number): process.Process
  return {
    pid = pid,
    start = "1",
    name = name,
    app = app,
    command = `/usr/bin/{app}`,
    user = "ana",
    threads = 2,
    memory = 100,
    cpu = cpu,
  }
end

local function names(list: { rows.Row }): { string }
  local found: { string } = {}

  for i, row in list do
    found[i] = row.name
  end

  return found
end

local processes = {
  running(30, "Web", "firefox", 0.1),
  running(20, "foot", "foot", 0.2),
  running(10, "firefox", "firefox", 0.2),
}
local each = rows.byProcess(processes)

check("the busiest first, and equal ones by pid", names(rows.sorted(each, "cpu", true)), { "firefox", "foot", "Web" })
check("names in any case", names(rows.sorted(each, "name", false)), { "firefox", "foot", "Web" })
check("sorting leaves the list alone", names(each), { "Web", "foot", "firefox" })

local apps = rows.byApp(processes)
check("one row per app", names(apps), { "firefox", "foot" })
check("an app adds up its processes", { apps[1].threads, apps[1].memory, #apps[1].processes }, { 4, 200, 2 })
check("adding up leaves the processes alone", processes[1].threads, 2)

check("a filter in any case", names(rows.matching(each, "WEB")), { "Web" })
check("a filter by app", names(rows.matching(each, "firefox")), { "Web", "firefox" })
check("a filter by pid", names(rows.matching(each, "20")), { "foot" })
check("a filter is not a pattern", names(rows.matching(each, ".")), {})

local function hasWindow(app: string): boolean
  return app == "foot"
end

local order: rows.Order = { column = "cpu", isDescending = true }
local closed = rows.tree(rows.sorted(rows.byApp(processes), "cpu", true), order, {}, hasWindow)
check("the apps with a window come first", names(closed), { "foot", "firefox" })

local open =
  rows.tree(rows.sorted(rows.byApp(processes), "cpu", true), order, { firefox = true, foot = true }, hasWindow)
check("an open app has its processes below it", names(open), { "foot", "firefox", "firefox", "Web" })
check("an app of one process has nothing to open", { open[1].isChild, open[3].isChild }, { nil, true } :: { any })

testing.finish()
