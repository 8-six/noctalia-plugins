--!strict

local testing = require("../../.tools/testing.luau")

local headset = require("../lib/headset.luau")
local sample = require("./sample.luau")

local check = testing.check

local function address(found: headset.Headset?): string?
  return if found then found.address else nil
end

check("a side that charges", headset.batteryOf(0x80 + 15), { level = 15, charging = true })
check("a side that is not there", { headset.batteryOf(0), headset.batteryOf(0x7F) }, {})
check("a function of a button", headset.functionName(headset.functionCode("noise") or 0), "noise")

local away, connecting, ready =
  sample.headset("a", "away"), sample.headset("b", "connecting"), sample.headset("c", "ready")

check("the pair whose controls answer is shown", address(headset.pick({ away, connecting, ready })), "c")
check("the pair of the user's choice wins", address(headset.pick({ connecting, ready }, "b")), "b")
check("a choice that left does not", address(headset.pick({ away, ready }, "a")), "c")
check("a pair that restarts stays", address(headset.pick({ away, sample.headset("d", "restarting") })), "d")
check("nothing is shown for a pair that is away", headset.pick({ away }), nil)

check("LDAC restarts them", headset.needsRestart(ready, "ldac"), true)
check("the game mode does not", headset.needsRestart(ready, "game"), false)

local own: headset.State = {
  battery = {},
  keys = { left_tap = "play" },
  noise = { mode = "anc", scene = "travel", level = 1 },
  timer = { minutes = 30, left = 12 },
}
check("it has the mode, in any scene", headset.has(own, "noise", { mode = "anc" }), true)
check("it has another scene", headset.has(own, "noise", { mode = "anc", scene = "wind" }), false)
check("it has the function of a button", headset.has(own, "key", { slot = "left_tap", ["function"] = "play" }), true)
check("it has the timer", headset.has(own, "timer", 30), true)
check("it has no such setting", headset.has(own, "ldac", false), false)

check("the brand is the first word", { headset.brandAndModel("SOUNDPEATS Capsule3 Pro+") }, {
  "SOUNDPEATS",
  "Capsule3 Pro+",
})

testing.finish()
