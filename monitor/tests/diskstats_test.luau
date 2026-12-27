--!strict

local testing = require("../../.tools/testing.luau")

local diskstats = require("../lib/diskstats.luau")

local check = testing.check

local DISKSTATS = [[
 259       0 nvme0n1 100 0 10 0 50 0 20 0 0 0 0
 259       1 nvme0n1p1 100 0 10 0 50 0 20 0 0 0 0
 253       0 dm-0 100 0 10 0 50 0 20 0 0 0 0
]]

local moved = diskstats.parse(DISKSTATS, { "nvme0n1", "dm-0" })
check("only the disk counts, in bytes", moved, { nvme0n1 = { read = 5120, written = 10240 } })

local later = { nvme0n1 = { read = 9120, written = 10240 }, sda = { read = 4096, written = 4096 } }
check("a rate, and a disk plugged in since then waits", diskstats.rate(moved, later, 2), { read = 2000, written = 0 })
check("the first reading has nothing to compare with", diskstats.rate({}, moved, 100), { read = 0, written = 0 })
check("two readings at once", diskstats.rate(moved, later, 0), { read = 0, written = 0 })

check("a snap image is full by design", diskstats.isWritable("squashfs"), false)
check("btrfs is not", diskstats.isWritable("btrfs"), true)

testing.finish()
