--!strict

local rules = require("../lib/rules.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function mistake(kind: rules.Kind, value: string): rules.Mistake?
  local rule = rules.new(kind, "*.example.com")
  rule.value = value

  return rules.mistake(rule)
end

check("a rule needs something to match", rules.mistake(rules.new("block", " ")), "match")
check("blocking needs no value", mistake("block", ""), nil)
check("a header is changed", mistake("header", "accept-language: pt-BR"), nil)
check("a header is removed", mistake("header", "x-debug:"), nil)
check("a header without a colon is a mistake", mistake("header", "accept-language"), "header")
check("a file has its whole path", mistake("file", "mock.json"), "file")
check("a file may be in the home", mistake("file", "~/mock.json"), nil)
check("a status is one of HTTP", mistake("status", "99"), "status")
check("a delay is a number", mistake("delay", "1s"), "delay")
check("a delay has an end", mistake("delay", "60001"), "delay")
check("a host goes to an address with a port", mistake("dns", "127.0.0.1:8000"), nil)
check("a host does not go to a page", mistake("dns", "http://127.0.0.1/"), "dns")

local list = rules.list({
  { id = "3", kind = "block", match = "ads.example.com", isOn = true },
  { id = "4", kind = "explode", match = "x", isOn = true },
  { id = "5", kind = "delay", match = "x", value = "soon", isOn = true },
  "nonsense",
})
check("what is wrong in the file is left out", #list, 1)
check("nothing is a list too", #rules.list(nil), 0)

local added = rules.new("delay", " /api/* ")
added.value = "800"
rules.save(list, added)
check("a new rule gets an id of its own", list[2].id, "4")
check("the spaces around are left out", list[2].match, "/api/*")

local changed = table.clone(list[1])
changed.isOn = false
rules.save(list, changed)
check("a known rule is replaced", #list, 2)
check("only those that are on count", rules.countOn(list), 1)

rules.remove(list, "3")
check("a rule is removed", list[1].id, "4")

testing.finish()
