--!strict
-- Work in turns: one job after the other, quick updates only meanwhile, and errors that stay in their job.

local testing = require("../../.tools/testing.luau")

local turns = require("../turns.luau")

local check = testing.check

local REST_MS = 2000
local intervals: { number } = {}
noctalia.setUpdateInterval = function(ms: number)
  table.insert(intervals, ms)
end

noctalia.log = function() end

local queue = turns.new(REST_MS)
check("nothing to do", turns.run(queue), false)
check("and nothing to hurry for", #intervals, 0)

local done: { string } = {}
local left = 3
turns.add(queue, function()
  left -= 1
  table.insert(done, `part {left}`)

  return left > 0
end)
turns.add(queue, function()
  error("broken")
end, function(message)
  table.insert(done, if string.find(message, "broken", 1, true) then "told" else message)
end)
turns.add(queue, function()
  table.insert(done, "last")
end)

check("the updates turn quick once", #intervals, 1)

while turns.run(queue) do
  continue
end

check("in order, whole, and past an error", done, { "part 2", "part 1", "part 0", "told", "last" })
check("back to the usual updates", intervals[#intervals], REST_MS)

local starved = false
turns.add(queue, function()
  local startedAt = os.clock()

  while os.clock() - startedAt < 0.01 do
    continue
  end
end)
turns.add(queue, function()
  starved = true
end)
turns.run(queue)
check("a long turn leaves the next job for later", starved, false)
turns.run(queue)
check("which is the next update", starved, true)

turns.rest(queue, 500)
check("another usual interval", intervals[#intervals], 500)

testing.finish()
