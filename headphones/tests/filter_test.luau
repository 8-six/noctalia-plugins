--!strict
local filter = require("../lib/filter.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local gain, frequency =
  filter.highest({ { frequency = 1000, gain = 6, quality = 1 }, { frequency = 100, gain = -6, quality = 1 } })
check("the peak", math.abs(gain - 6) < 0.1, true)
check("is at the frequency of the band", math.abs(frequency - 1000) <= 20, true)
check("nothing goes up", { filter.highest({ { frequency = 1000, gain = -6, quality = 1 } }) }, { 0, 20 })
check("in hundredths", { filter.hundredths(-2.38), filter.hundredths(0.7) }, { -238, 70 })

testing.finish()
