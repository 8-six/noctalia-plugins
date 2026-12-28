--!strict

local testing = require("../../.tools/testing.luau")

local equalizer = require("../lib/equalizer.luau")
local sample = require("./sample.luau")

local check = testing.check
local features = sample.headset("a", "ready").features

check("a preset starts the user's curve flat", equalizer.own({ preset = "default" }, features), { 0, 0, 0 })
check("the user's curve is kept", equalizer.own({ preset = "custom", gains = { 1, 2, 3 } }, features), { 1, 2, 3 })

local gains = { 1, 2, 3 }
check("one band changes", equalizer.withGain(gains, 2, -4), { preset = "custom", gains = { 1, -4, 3 } })
check("and the drawn curve does not", gains, { 1, 2, 3 })

local line = equalizer.line({ 0, 10, -10 }, 10, 1)
check("the line starts at the first band", line[1], 0.5)
check("and ends at the last", line[#line], 0)
check("it goes through the one between", line[(#line + 1) / 2], 1)
check("and stays inside the height it may take", math.max(table.unpack(equalizer.line({ 10, 0 }, 10, 0.5))), 0.75)

check("thousands are short", equalizer.frequency(16000), "16k")
check("the rest is whole", equalizer.frequency(125), "125")
check("a gain has its sign", equalizer.gain(3), "+3")
check("0 has none", equalizer.gain(0), "0")

testing.finish()
