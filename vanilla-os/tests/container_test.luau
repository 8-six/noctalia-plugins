--!strict

local testing = require("../../.tools/testing.luau")

local container = require("../lib/container.luau")

local check = testing.check

local function item(id: string, name: string, manager: string): any
  return { InternalName = id, Name = name, Stack = { Name = `{manager}-stack`, PkgManager = manager } }
end

local list = container.subsystems({ item("apx-dev", "dev", "apt"), item("apx-alpine-dev", "Alpine Dev", "apk"), 1 })
assert(list, "a list")
check("by name, without what is not one", #list, 2)
check("the first", list[1].id, "apx-alpine-dev")
check("its name and stack", list[1].subsystem, { name = "Alpine Dev", stack = "apk-stack", manager = "apk" })
check("none", container.subsystems({}), {})
check("not a list", container.subsystems(nil), nil)

local known = table.clone(list)
known[1].isUpdating, known[2].result = true, "updated" :: "updated"
local merged = container.merged(known, { container.new("apx-dev"), container.new("apx-new") })
check("the result stays", merged[1].result, "updated")
check("a new one", merged[2].id, "apx-new")
check("one that is gone stays while it is updated", merged[3].id, "apx-alpine-dev")
known[1].isUpdating = false
check("and no longer", #container.merged(known, {}), 0)

local argv = container.update(list[1])
check("the name is one argument", { table.unpack(argv, 6) }, { "apx", "Alpine Dev", "run", "sudo", "sh" })
check("the manager of the stack comes first", string.find(argv[5], "in apk pacman", 1, true) ~= nil, true)

local other = container.update(container.new("apx-x", { name = "x", stack = "x", manager = "$(id)" }))
check("an unknown manager stays out of the script", string.find(other[5], "$(id)", 1, true), nil)

local vso = container.update(container.new(container.VSO))
check("VSO's", { table.unpack(vso, 6) }, { "vso", "native", "run", "--no-reset", "sudo", "sh" })

check("it reached the end", container.problem(0, "…\nnoctalia: up to date\n"), nil)
check("a subsystem that is gone", container.problem(0, "Usage: apx"), { cause = "gone", line = "" })
check(
  "a failure",
  container.problem(1, "no known package manager"),
  { cause = "manager", line = "no known package manager" }
)

testing.finish()
