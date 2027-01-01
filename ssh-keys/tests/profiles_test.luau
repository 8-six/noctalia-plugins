--!strict

local testing = require("../../.tools/testing.luau")

local profiles = require("../lib/profiles.luau")
local sample = require("./sample.luau")

local check = testing.check
local PICTURE = "https://avatars.githubusercontent.com/u/1?v=4"

local function login(mail: string, greeted: string?, known: profiles.Profiles?): string?
  local one = table.clone(sample.book().accounts[2])
  one.mail = mail

  return profiles.loginOf(one, known or {}, greeted)
end

local found = profiles.parse(200, { type = "Organization", avatar_url = PICTURE }, 5) :: profiles.Profile
check("an organization", found.kind, "organization")
check("its picture", profiles.pictureUrl(found), `{PICTURE}&s=128`)
check("somebody", (profiles.parse(200, { type = "User" }, 5) :: any).kind, "user")
check("a name that nobody has", (profiles.parse(404, nil, 5) :: any).kind, "none")
check("too many questions", profiles.parse(403, { message = "rate limit" }, 5), nil)
check(
  "a picture from elsewhere",
  (profiles.parse(200, { type = "User", avatar_url = "file:///x" }, 5) :: any).picture,
  ""
)

check("the private e-mail of GitHub", login("123+Ana-Dev@users.noreply.github.com"), "ana-dev")
check("its older form", login("ana-dev@users.noreply.github.com"), "ana-dev")
check("how the site greeted it", login("ana@example.com", "Ana-Dev"), "ana-dev")
local named = table.clone(sample.book().accounts[2])
named.name, named.mail = "@Ana-Dev", "ana@example.com"
check("a name with @", profiles.loginOf(named, {}, "other"), "ana-dev")
check(
  "an address that is an organization",
  login("ana@example.com", nil, { ["ana-dev"] = { kind = "organization", at = 1, picture = "" } }),
  "ana-dev"
)
check("nothing to go by", login("ana@example.com"), nil)
check(
  "an address that is somebody",
  login("ana@example.com", nil, { ["ana-dev"] = { kind = "user", at = 1, picture = "" } }),
  "ana-dev"
)
check("a name that is a path", login("../x@users.noreply.github.com"), nil)

check("a week is fine", profiles.isOld({ kind = "user", at = 0, picture = "" }, 7 * 86400), false)
check("more is not", profiles.isOld({ kind = "user", at = 0, picture = "" }, 7 * 86400 + 1), true)
check("a name in the file that is a path", profiles.normalize({ ["../x"] = { kind = "user" } }), {})

testing.finish()
