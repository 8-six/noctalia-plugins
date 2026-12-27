--!strict

local testing = require("../../.tools/testing.luau")

local histories = require("../lib/history.luau")

local check = testing.check

local points = histories.points({ 5, 20 }, 10)
check("a graph always has the same length", #points, 120)
check("a short history starts at the right", { points[1], points[118], points[119] }, { 0, 0, 0.5 })
check("nothing leaves the graph", points[120], 1)
check("upside down", histories.reversed({ 1, 2, 3 }), { 3, 2, 1 })

local function moving(received: number, sent: number): histories.History
  return { processor = {}, received = { received }, sent = { sent } }
end

check("a quiet network has the smallest scale", histories.networkScale(moving(10, 0)), 65536)
check("the busier direction decides", histories.networkScale(moving(10, 100000)), 131072)
check("the highest point keeps clear of the top", histories.networkScale(moving(65536, 0)), 131072)

local history = histories.new()

for use = 1, 121 do
  histories.add(history, {
    uptimeSeconds = 0,
    processor = { model = "", use = use, cores = {}, load = 0 },
    memory = { totalBytes = 0, usedBytes = 0, cacheBytes = 0, swapTotalBytes = 0, swapUsedBytes = 0 },
    network = { received = 0, sent = 0 },
    disks = { read = 0, written = 0, mounts = {} },
  })
end

check("the oldest sample leaves", { #history.processor, history.processor[1] }, { 120, 2 })

testing.finish()
