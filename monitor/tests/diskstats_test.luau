--!strict

local testing = require("../../.tools/testing.luau")

local diskstats = require("../lib/diskstats.luau")

local check = testing.check

local DISKSTATS = [[
 259       0 nvme0n1 100 0 10 0 50 0 20 0 0 300 0
 259       1 nvme0n1p1 100 0 10 0 50 0 20 0 0 0 0
 253       0 dm-0 100 0 10 0 50 0 20 0 0 0 0
]]

local moved = diskstats.parse(DISKSTATS, { "nvme0n1", "dm-0" })
check("only the disk counts, in bytes", moved, { nvme0n1 = { read = 5120, written = 10240, busyMs = 300 } })

local later = {
  nvme0n1 = { read = 9120, written = 10240, busyMs = 800 },
  sda = { read = 4096, written = 4096, busyMs = 100 },
}
local both, idle = { "nvme0n1", "sda" }, { read = 0, written = 0, activity = 0 }
local rate = diskstats.rate(moved, later, 2, both)
check("a rate, and a disk plugged in since then waits", rate, { read = 2000, written = 0, activity = 0.25 })
check("only the disks that were asked for", diskstats.rate(moved, later, 2, { "sda" }), idle)
check("the first reading has nothing to compare with", diskstats.rate({}, moved, 100, both), idle)
check("two readings at once", diskstats.rate(moved, later, 0, both), idle)

check("a partition of an NVMe disk", diskstats.wholeDisk("nvme0n1p2", { "sda", "nvme0n1" }), "nvme0n1")
check("a partition of a SATA disk", diskstats.wholeDisk("sda1", { "sda" }), "sda")
check("a disk without partitions", diskstats.wholeDisk("sdb", { "sda", "sdb" }), "sdb")
check("a longer name is another disk", diskstats.wholeDisk("nvme0n12", { "nvme0n1" }), nil)
check("so is one with more letters", diskstats.wholeDisk("sdaa1", { "sda" }), nil)

check("a snap image is full by design", diskstats.isWritable("squashfs"), false)
check("btrfs is not", diskstats.isWritable("btrfs"), true)

testing.finish()
