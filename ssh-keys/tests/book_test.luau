--!strict

local testing = require("../../.tools/testing.luau")

local address = require("../lib/address.luau")
local book = require("../lib/book.luau")
local sample = require("./sample.luau")

local check = testing.check
local shown = sample.book()

local function owner(words: string): string?
  local found = book.accountFor(shown, address.parse(words) :: any)

  return if found then found.id else nil
end

check("a repository of an organization", owner("git@github.com:ana-dev/dotfiles.git"), "personal")
check("the longest rule counts", owner("acme/fork"), "personal")
check("a name that only begins alike", owner("ana-developer/x"), nil)
check("the letters of the rule", owner("Acme/app"), "acme")
check("small letters for a rule with large ones", owner("acme/app"), "acme")
check("other letters are another name", owner("ACME/app"), nil)
check("a whole host with its port", owner("ssh://git@git.acme.example:2222/any/thing"), "acme")
check("the host without the port", owner("git@git.acme.example:any/thing"), nil)

local odd = book.normalize({
  accounts = { { id = "../x", name = "Bad" }, { id = "a", name = "A\nB", places = { { host = 'a"b', path = "" } } }, 7 },
  keys = {
    { kind = "ssh-ed25519", blob = "AA\nHost *", name = "x" },
    { kind = "ssh-ed25519", blob = "AAA=", name = "k" },
  },
  choices = { policy = "other", isOn = "yes", signsTags = false },
})

check("an id that is a path is left out", #odd.accounts, 1)
check("a name stays on its line", odd.accounts[1].name, "A B")
check("a place with quotes is left out", #odd.accounts[1].places, 0)
check("a key that would add lines", #odd.keys, 1)
check("an unknown policy", odd.choices.policy, "leave")
check("a choice of another type", odd.choices.isOn, true)
check("a choice that was made", odd.choices.signsTags, false)
check("nothing at all", #book.normalize(nil).accounts, 0)

local sorted = book.normalize({
  accounts = {
    {
      id = "b",
      name = "@beta",
      places = { { host = "github.com", path = "Zed" }, { host = "github.com", path = "abc" } },
    },
    { id = "a", name = "@Alfa" },
    { id = "8", name = "@8" },
  },
})
check(
  "accounts from A to Z",
  { sorted.accounts[1].id, sorted.accounts[2].id, sorted.accounts[3].id },
  { "8", "a", "b" }
)
check("and their addresses", sorted.accounts[3].places[1].path, "abc")

check("an id from a name", book.newId({}, "Estúdio Norte!"), "est-dio-norte")
check("an id that is taken", book.newId({ { id = "acme" } }, "Acme"), "acme-2")
check("a name without letters", book.newId({}, "你好"), "item")

local one = table.clone(shown.accounts[1])
check("an account that is fine", book.accountProblem(one), nil)
one.author = "..."
check("a name that git refuses", book.accountProblem(one), "author")
one.author, one.mail = "Ana", "ana"
check("an address that is none", book.accountProblem(one), "mail")

testing.finish()
