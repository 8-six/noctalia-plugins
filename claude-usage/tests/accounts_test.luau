--!strict

local testing = require("../../.tools/testing.luau")

local account = require("../lib/account.luau")
local folders = require("../lib/folders.luau")
local usage = require("../lib/usage.luau")

local check = testing.check
local HOME = "/home/ana"

local listed = folders.listed({ "~/.claude/", "My work = ~/.claude-work", "/srv/claude", "nonsense", "" }, HOME)

check("what is not a path is left out", #listed, 3)
check("the default folder", listed[1], { path = "/home/ana/.claude", isDefault = true })
check("a name of its own", listed[2], { path = "/home/ana/.claude-work", name = "My work", isDefault = false })
check("a whole path", listed[3].path, "/srv/claude")

check("a folder of another account", folders.isLike(".claude-work"), true)
check("one in .config", folders.isLike("claude-work"), true)
check("the default one is known already", folders.isLike(".claude"), false)
check("another program", folders.isLike(".claudette"), false)

local plain: folders.Folder = { path = "/home/ana/.claude", isDefault = true }
check("the setting names it", folders.label(listed[2], "team", "Acme", "Ana"), "My work")
check(
  "the folder does",
  folders.label({ path = "/home/ana/.claude-study", isDefault = false }, "pro", nil, "Ana"),
  "Study"
)
check("a team has the name of the organization", folders.label(plain, "team", "Acme", "Ana"), "Acme")
check("and a person their own", folders.label(plain, "pro", "ana's Organization", "Ana"), "Ana")
check("nobody knows", folders.label(plain, nil, nil, nil), "Claude")
check("letters of two words", folders.letters("My work"), "MW")
check("of one", folders.letters("Study"), "ST")
check("of a short one", folders.letters("A"), "A")

local function one(name: string, last: string?): account.Account
  local used = usage.empty()
  used.last = last

  return { id = name, name = name, answer = "ok" :: account.Answer, usage = used }
end

local accounts = { one("Acme", "2027-01-01T09:00:00Z"), one("Study", "2027-01-01T10:00:00Z"), one("Home", nil) }

local function names(which: string, name: string): { string }
  local found: { string } = {}

  for i, chosen in account.chosen(accounts, which, name) do
    found[i] = chosen.name
  end

  return found
end

check("the last one that answered is in use", names("in_use", ""), { "Study" })
check("all", names("all", ""), { "Acme", "Study", "Home" })
check("one by its name", names("one", "home"), { "Home" })
check("a name that is gone leaves the one in use", names("one", "Old"), { "Study" })
check("no accounts", account.chosen({}, "in_use", ""), {})

testing.finish()
