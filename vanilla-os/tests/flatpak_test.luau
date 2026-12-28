--!strict

local testing = require("../../.tools/testing.luau")

local flatpak = require("../lib/flatpak.luau")

local check = testing.check

local function entry(id: string, name: string): any
  return { application_id = id, name = name, ref = `app/{id}/x86_64/stable`, download_size = "1.1 MB" }
end

check("an app with an update", flatpak.updates({ entry("org.a.Editor", "Editor") }), {
  { ref = "app/org.a.Editor/x86_64/stable", id = "org.a.Editor", name = "Editor", size = "1.1 MB" },
})
check(
  "by name, in any case, and once when it is installed twice",
  #flatpak.updates({ entry("b", "zoom"), entry("a", "Files"), entry("b", "zoom") }),
  2
)
check("the first is the first by name", flatpak.updates({ entry("b", "alpha"), entry("a", "Beta") })[1].id, "b")
check("an app without a name shows its id", flatpak.updates({ entry("org.a.B", "") })[1].name, "org.a.B")
check("no remote, no answer", flatpak.updates(nil), {})

local list = flatpak.updates({ entry("a", "A"), entry("b", "B"), entry("c", "C") })
local A, B, C = list[1].ref, list[2].ref, list[3].ref
check("only an app of the list can be updated", flatpak.known(list, { C, "app/d/x86_64/stable", A }), { A, C })
check("all of them", flatpak.known(list, { flatpak.ALL }), { A, B, C })
check("the list without the ones that are done", flatpak.without(list, { A, C }), { list[2] })

testing.finish()
