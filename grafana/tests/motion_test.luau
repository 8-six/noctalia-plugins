--!strict
-- Springs: where they land, how long they take and what a delay does.

local testing = require("../../.tools/testing.luau")

local motion = require("../ui/motion.luau")

local check = testing.check

local FRAME_MS = 16

local function run(animator: motion.Animator, frames: number)
  for _ = 1, frames do
    motion.tick(animator, FRAME_MS)
  end
end

local moving = motion.new()
check("a new value starts at its target", motion.value(moving, "x", 10, motion.EFFECT), 10)
check("nothing moves at rest", motion.isActive(moving), false)
motion.value(moving, "x", 20, motion.EFFECT)
check("a new target moves", motion.isActive(moving), true)
run(moving, 3)
local midway = motion.value(moving, "x", 20, motion.EFFECT)
check("it is on the way after a few frames", midway > 10 and midway < 20, true)
run(moving, 200)
check("it arrives exactly", motion.value(moving, "x", 20, motion.EFFECT), 20)
check("and stops asking for frames", motion.isActive(moving), false)

local landing = motion.new()
motion.enter(landing, "n", 0, 285, motion.SLOW_EFFECT)
local drawn = 0

while motion.tick(landing, FRAME_MS) do
  drawn = motion.value(landing, "n", 285, motion.SLOW_EFFECT)
end

check("the last frame drawn shows the target", drawn, 285)

local delayed = motion.new()
motion.enter(delayed, "card:a:fade", 0, 1, motion.EFFECT, 100)
run(delayed, 3)
check("a delay holds the start", motion.value(delayed, "card:a:fade", 1, motion.EFFECT), 0)
check("a waiting value counts as active", motion.isActiveFor(delayed, "card:a:"), true)
check("prefixes are separate", motion.isActiveFor(delayed, "card:b:"), false)
motion.forget(delayed, "card:a:")
check("forget drops it", motion.has(delayed, "card:a:fade"), false)

local still = motion.new()
still.isEnabled = false
motion.value(still, "x", 0, motion.EFFECT)
check("without animations it jumps", motion.value(still, "x", 5, motion.EFFECT), 5)

testing.finish()
