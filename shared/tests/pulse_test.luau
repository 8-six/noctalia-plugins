--!strict

local testing = require("../../.tools/testing.luau")

local pulse = require("../pulse.luau")

local check = testing.check

local intervals: { number } = {}
local isAnimated: any = nil
local now = 0

noctalia.setUpdateInterval = function(ms: number)
  table.insert(intervals, ms)
end
noctalia.getSetting = function()
  return isAnimated
end
noctalia.nowMs = function()
  return now
end

check("the color", pulse.share(0), 1)
check("half way it is off", pulse.share(700), 0)
check("and back", pulse.share(1400), 1)

local own = pulse.new(60000)
check("it rests", pulse.color(own, "primary"), "primary")
pulse.set(own, true)
pulse.set(own, true)
check("it moves, and asks for that once", intervals, { 60000, 50 })
check("in color", pulse.color(own, "primary"), "primary/1.00")
now = 700
check("without", pulse.color(own, "primary"), "primary/0.00")
pulse.set(own, false, 1000)
check("it rests again", intervals, { 60000, 50, 1000 })

isAnimated = false
pulse.set(own, true)
check("a shell that does not move", intervals, { 60000, 50, 1000 })
check("keeps the color", pulse.color(own, "primary"), "primary")
testing.finish()
