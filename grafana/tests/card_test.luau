--!strict
-- What a card resolves to: its title, its kind and the card a widget asked for.

local testing = require("../../.tools/testing.luau")

local card = require("../lib/card.luau")

local check = testing.check

local function idOf(found: any): string?
  return if found then found.id else nil
end

local cfg: any = {
  layout = { order = { "c-b", "c-a" } },
  cards = {
    { id = "c-a", source = { upstream = { spec = { title = "Availability (%)" } } }, aliases = { "Availability" } },
    { id = "c-b", overrides = { title = "Load average" }, source = { upstream = { spec = { title = "Load" } } } },
  },
}
check("ref empty = first in grid", idOf(card.resolve(cfg, "")), "c-b")
check("ref id", idOf(card.resolve(cfg, "c-a")), "c-a")
check("ref title override", idOf(card.resolve(cfg, "load average")), "c-b")
check("ref alias", idOf(card.resolve(cfg, "availability")), "c-a")
check("ref missing", card.resolve(cfg, "nothing"), nil)
local cc: any = {}
card.rememberTitle(cc, "A", "B")
card.rememberTitle(cc, "B", "C")
card.rememberTitle(cc, "A", "D")
check("aliases kept", cc.aliases, { "B", "A" })
card.rememberTitle(cc, "X", "X")
check("same title ignored", #cc.aliases, 2)

testing.finish()
