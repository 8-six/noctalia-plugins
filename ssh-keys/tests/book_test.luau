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

local function server(host: string): string?
  local found = book.serverFor(shown, host)

  return if found then found.id else nil
end

check("a repository of an organization", owner("git@github.com:ana-dev/dotfiles.git"), "personal")
check("the longest rule counts", owner("acme/fork"), "personal")
check("a name that only begins alike", owner("ana-developer/x"), nil)
check("the letters of the rule", owner("Acme/app"), "acme")
check("small letters for a rule with large ones", owner("acme/app"), "acme")
check("other letters are another name", owner("ACME/app"), nil)
check("which the panel can say", (book.almost(shown, address.parse("ACME/app") :: any) :: any).path, "Acme")
check("a whole host with its port", owner("ssh://git@git.acme.example:2222/any/thing"), "acme")
check("the host without the port", owner("git@git.acme.example:any/thing"), nil)

check("a pattern of a server", server("db.lab.example"), "lab")
check("a name comes before a pattern", server("web1.lab.example"), "web")
check("one that is left out", server("old.lab.example"), nil)
check("numbers", server("10.0.3.4"), "lab")
check("a dot is a dot", server("dbxlab.example"), nil)

local odd = book.normalize({
  accounts = { { id = "../x", name = "Bad" }, { id = "a", name = "A\nB", places = { { host = 'a"b', path = "" } } }, 7 },
  servers = { { id = "s", hosts = { "ok.example", "bad host", "-o", 3 }, user = "a b", port = 70000, jump = "-oX" } },
  keys = {
    { kind = "ssh-ed25519", blob = "AA\nHost *", name = "x" },
    { kind = "ssh-ed25519", blob = "AAA=", name = "k" },
  },
  choices = { policy = "other", isOn = "yes", signsTags = false },
})

check("an id that is a path is left out", #odd.accounts, 1)
check("a name stays on its line", odd.accounts[1].name, "A B")
check("a place with quotes is left out", #odd.accounts[1].places, 0)
check("only patterns that are some", odd.servers[1].hosts, { "ok.example" })
check("a user with a space", odd.servers[1].user, "")
check("a port that is none", odd.servers[1].port, nil)
check("an option as a jump", odd.servers[1].jump, "")
check("a key that would add lines", #odd.keys, 1)
check("an unknown policy", odd.choices.policy, "leave")
check("a choice of another type", odd.choices.isOn, true)
check("a choice that was made", odd.choices.signsTags, false)
check("nothing at all", #book.normalize(nil).accounts, 0)

check("an id from a name", book.newId({}, "Estúdio Norte!"), "est-dio-norte")
check("an id that is taken", book.newId({ { id = "acme" } }, "Acme"), "acme-2")
check("a name without letters", book.newId({}, "你好"), "item")

local one = table.clone(shown.accounts[1])
check("an account that is fine", book.accountProblem(one), nil)
one.author = "..."
check("a name that git refuses", book.accountProblem(one), "author")
one.author, one.mail = "Ana", "ana"
check("an address that is none", book.accountProblem(one), "mail")
check("hosts as typed", book.hosts("a.example, *.b.example 10.0.?"), { "a.example", "*.b.example", "10.0.?" })
check("hosts that are none", book.hosts("a.example, -x"), nil)

testing.finish()
