--!strict
-- What a file with an arrangement can say.

local testing = require("../../.tools/testing.luau")

local arrangement = require("../lib/arrangement.luau")

local check = testing.check

check("no file, the usual layout", arrangement.normalize(nil), { hidden = {}, looks = {} })

local read = arrangement.normalize({
  places = { memory = { x = 0, y = 0, w = 4, h = 2 } },
  hidden = { disks = true, network = "yes" },
  looks = { memory = { chart = "columns", color = "hotpink" }, disks = 3 },
})

check("the places stay", read.places, { memory = { x = 0, y = 0, w = 4, h = 2 } })
check("only `true` hides a card", read.hidden, { disks = true })
check("a choice that does not exist follows the settings", read.looks, { memory = { chart = "columns" } })

testing.finish()
