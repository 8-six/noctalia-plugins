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

local list = flatpak.updates({ entry("org.a.Editor", "Editor") })
check("only an app of the list can be updated", flatpak.has(list, "app/org.a.Other/x86_64/stable"), false)

testing.finish()
