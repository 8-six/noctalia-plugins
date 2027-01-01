--!strict

local testing = require("../../.tools/testing.luau")

local prices = require("../lib/prices.luau")
local usage = require("../lib/usage.luau")

local check = testing.check

local function line(...: string): string
  return table.concat({ ... }, "\t")
end

local read = usage.read(table.concat({
  "broken",
  line("session", "/home/ana/shop"),
  line("session", "/home/ana/api/"),
  line("use", "today", "claude-opus-5-6", "short", "standard", "1000000", "100000", "2000000", "0", "500000"),
  line("use", "today", "claude-haiku-5-5", "long", "standard", "200000", "0", "0", "0", "0"),
  line("use", "before", "claude-opus-5-5-20261001", "short", "fast", "0", "1000000", "0", "0", "0"),
  line("use", "before", "<synthetic>", "short", "standard", "0", "0", "0", "0", "0"),
  line("lines", "today", "12", "3"),
  line("lines", "before", "100", "40"),
  line("last", "2027-01-01T10:00:00.000Z"),
}, "\n"))

check("tokens leave out what came from the cache", read.today.tokens, 1800000)
check("which is counted on its own", read.today.cached, 2000000)
check("the week has today in it", read.week.tokens, 2800000)
-- 4 + 2 + 0.4 + 4 for Opus, and 0.1 for Haiku.
check("the cost of today", string.format("%.2f", read.today.cost), "10.50")
check("a fast answer costs twice as much", string.format("%.2f", read.week.cost), "50.50")
check("a message of the program itself has no price to miss", read.week.isPartial, false)
check("the largest model first", { read.families[1].name, read.families[2].name }, { "Opus", "Haiku" })
check("lines", { read.today.added, read.today.removed, read.week.added, read.week.removed }, { 12, 3, 112, 43 })
check("a session has the name of its folder", read.sessions, { "api", "shop" })
check("the last answer", read.last, "2027-01-01T10:00:00.000Z")
check("nothing at all", usage.read("").today.tokens, 0)

local odd = usage.read(line("use", "today", "glm-9", "short", "standard", "10", "5", "0", "0", "0"))
check(
  "a model without a price makes the cost partial",
  { odd.today.isPartial, odd.families[1].name },
  { true, "glm-9" }
)

check("a version", prices.version("claude-opus-5-6"), "opus-5-6")
check("a date is no version", prices.version("claude-sonnet-4-20250514"), "sonnet-4")
check("a version and a date", prices.version("claude-haiku-4-5-20251001"), "haiku-4-5")
check("a name from Bedrock", prices.version("us.anthropic.claude-opus-4-1-20250805-v1:0"), "opus-4-1")
check("an old name", prices.version("claude-3-5-sonnet-20241022"), nil)

testing.finish()
