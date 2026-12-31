--!strict

local testing = require("../../.tools/testing.luau")

local equalizer = require("../lib/equalizer.luau")
local sample = require("./sample.luau")

local check = testing.check
local features = sample.headset("a", "ready").features

check("a flat curve has every band", equalizer.flat(features), { preset = "custom", gains = { 0, 0, 0 } })
check(
  "the user's curve has its gains",
  equalizer.gainsOf({ preset = "custom", gains = { 1, 2, 3 } }, features),
  { 1, 2, 3 }
)
check("a preset that the model does not tell has none", equalizer.gainsOf({ preset = "default" }, features), nil)

local gains = { 1, 2, 3 }
check("one band changes", equalizer.withGain(gains, 2, -4), { preset = "custom", gains = { 1, -4, 3 } })
check("and the drawn curve does not", gains, { 1, 2, 3 })

check("thousands are short", equalizer.frequency(16000), "16k")
check("the rest is whole", equalizer.frequency(125), "125")
check("a gain has its sign", equalizer.gain(3), "+3")
check("0 has none", equalizer.gain(0), "0")

testing.finish()
