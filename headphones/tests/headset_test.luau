--!strict

local testing = require("../../.tools/testing.luau")

local headset = require("../lib/headset.luau")
local sample = require("./sample.luau")

local check = testing.check

local function address(found: headset.Headset?): string?
  return if found then found.address else nil
end

check("another line is not a list", headset.parse({ exit = 1 }), nil)
check("text is not a list", headset.parse("starting"), nil)
check(
  "headphones without controls have no battery and no keys",
  (headset.parse({ headphones = { { state = {} } } }) :: any)[1].state,
  { battery = {}, keys = {} }
)

local away, connecting, ready =
  sample.headset("a", "away"), sample.headset("b", "connecting"), sample.headset("c", "ready")

check("the pair whose controls answer is shown", address(headset.pick({ away, connecting, ready })), "c")
check("the pair of the user's choice wins", address(headset.pick({ connecting, ready }, "b")), "b")
check("a choice that left does not", address(headset.pick({ away, ready }, "a")), "c")
check("a pair that restarts stays", address(headset.pick({ away, sample.headset("d", "restarting") })), "d")
check("nothing is shown for a pair that is away", headset.pick({ away }), nil)

check("LDAC restarts them", headset.needsRestart(ready, "ldac"), true)
check("the game mode does not", headset.needsRestart(ready, "game"), false)

check("the brand is the first word", { headset.brandAndModel("SOUNDPEATS Capsule3 Pro+") }, {
  "SOUNDPEATS",
  "Capsule3 Pro+",
})

testing.finish()
