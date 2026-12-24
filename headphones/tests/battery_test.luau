--!strict

local testing = require("../../.tools/testing.luau")

local battery = require("../lib/battery.luau")

local check = testing.check

local function at(level: number, isCharging: boolean?)
  return { level = level, charging = isCharging == true }
end

local earbuds = { left = at(80), right = at(35), case = at(10) }
check("the emptier earbud counts, and the case does not", battery.lowest(earbuds), at(35))
check("headphones have one", battery.lowest({ main = at(90) }), at(90))
check("nothing is known yet", battery.lowest({}), nil)

check("at the limit it says so", { battery.alert(at(20), 20, false) }, { true, true })
check("once", { battery.alert(at(15), 20, true) }, { false, true })
check("a level that wavers does not say it again", { battery.alert(at(22), 20, true) }, { false, true })
check("a charged one can say it again later", { battery.alert(at(60), 20, true) }, { false, false })
check("while it charges there is nothing to do", { battery.alert(at(10, true), 20, true) }, { false, false })
check("a limit of 0 turns it off", { battery.alert(at(0), 0, false) }, { false, false })

local _, side = battery.lowest(earbuds)
check("it says which one", side, "right")

testing.finish()
