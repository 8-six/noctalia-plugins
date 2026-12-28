--!strict
-- The arrows between cards, and the double click on one.

local testing = require("../../.tools/testing.luau")

local bento = require("../bento.luau")
local clicks = require("../clicks.luau")
local cursor = require("../cursor.luau")

local check = testing.check

local places: bento.Places = {
  processor = { x = 0, y = 0, w = 4, h = 2 },
  memory = { x = 4, y = 0, w = 4, h = 2 },
  disks = { x = 8, y = 0, w = 4, h = 2 },
  processes = { x = 0, y = 2, w = 12, h = 7 },
}
check("it begins at the first card", cursor.next(places, nil, "Down"), "processor")
check("a card that is gone counts as none", cursor.next(places, "network", "Right"), "processor")
check("the nearest at the right", cursor.next(places, "processor", "Right"), "memory")
check("the nearest at the left", cursor.next(places, "disks", "Left"), "memory")
check("the one below", cursor.next(places, "disks", "Down"), "processes")
check("back up to the first of the line", cursor.next(places, "processes", "Up"), "processor")
check("nothing past the edge", cursor.next(places, "disks", "Right"), "disks")
check("nothing without cards", cursor.next({}, nil, "Up"), nil)
check("a chord", { cursor.direction("ctrl+Left") }, { "Left" })
check("another key", cursor.direction("Left"), nil)

local both = clicks.new()
check("the first click", clicks.isDouble(both, "a", 1000), false)
check("the second", clicks.isDouble(both, "a", 1300), true)
check("a third starts over", clicks.isDouble(both, "a", 1400), false)
check("on another card", clicks.isDouble(both, "b", 1500), false)
check("too late", clicks.isDouble(both, "b", 2000), false)

testing.finish()
