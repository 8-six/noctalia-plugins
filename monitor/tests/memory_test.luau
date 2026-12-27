--!strict

local testing = require("../../.tools/testing.luau")

local memory = require("../lib/memory.luau")

local check = testing.check

local MEMINFO = [[
MemTotal:           1000 kB
MemFree:             200 kB
MemAvailable:        600 kB
SwapTotal:           100 kB
SwapFree:             75 kB
]]

local parsed = memory.parse(MEMINFO)
check("what programs can still get is not in use", parsed.usedBytes, 409600)
check("the cache is what is available but not free", parsed.cacheBytes, 409600)
check("swap in use", parsed.swapUsedBytes, 25600)
check("nothing to read is no memory", memory.parse("").totalBytes, 0)

check("a share", memory.share(1, 4), 0.25)
check("no swap has no share", memory.share(0, 0), 0)

testing.finish()
