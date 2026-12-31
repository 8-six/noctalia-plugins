--!strict

local testing = require("../../.tools/testing.luau")

local sample = require("../lib/sample.luau")
local warning = require("../lib/warning.luau")

local check = testing.check

local SECOND = 1000

local function computer(disk: number, used: number, celsius: number?): sample.Sample
  return {
    uptimeSeconds = 0,
    processor = { model = "", use = 0, cores = {}, celsius = celsius, load = 0 },
    memory = { totalBytes = 100, usedBytes = used, cacheBytes = 0, swapTotalBytes = 0, swapUsedBytes = 0 },
    network = { received = 0, sent = 0 },
    disks = {
      read = 0,
      written = 0,
      activity = 0,
      mounts = {
        { path = "/", filesystem = "btrfs", usedBytes = disk, totalBytes = 100 },
        { path = "/home", filesystem = "btrfs", usedBytes = disk, totalBytes = 100 },
        { path = "/data", filesystem = "ext4", usedBytes = 10, totalBytes = 200 },
      },
    },
  }
end

local function ids(list: { warning.Warning }): string
  local found: { string } = {}

  for i, item in list do
    found[i] = item.id
  end

  return table.concat(found, " ")
end

local disks = warning.new()
local ONLY_DISK: warning.Limits = { disk = 0.9 }
check("a disk under the limit is quiet", ids(warning.check(disks, computer(89, 0), ONLY_DISK, 0)), "")
local full = warning.check(disks, computer(92, 0), ONLY_DISK, 1)
check("a full volume is told once for all its folders", ids(full), "disk:/")
check("with what is free", full[1].freeBytes, 8)
check("and only one time", ids(warning.check(disks, computer(93, 0), ONLY_DISK, 2)), "")
warning.check(disks, computer(89, 0), ONLY_DISK, 3)
check("around the limit it is not news", ids(warning.check(disks, computer(91, 0), ONLY_DISK, 4)), "")
warning.check(disks, computer(80, 0), ONLY_DISK, 5)
check("after it was freed it is", ids(warning.check(disks, computer(91, 0), ONLY_DISK, 6)), "disk:/")
local restarted = warning.new({ ["disk:/"] = true })
check("nor after a restart", ids(warning.check(restarted, computer(95, 0), ONLY_DISK, 0)), "")

local held = warning.new()
local OTHERS: warning.Limits = { memory = 0.9, celsius = 85 }
check("a peak waits", ids(warning.check(held, computer(99, 95, 90), OTHERS, 0)), "")
check("the heat went away", ids(warning.check(held, computer(99, 95, 60), OTHERS, 30 * SECOND)), "")
check("memory stayed full", ids(warning.check(held, computer(99, 95, 90), OTHERS, 60 * SECOND)), "memory")
check("the heat counts from its return", ids(warning.check(held, computer(99, 95, 90), OTHERS, 119 * SECOND)), "")
check("and then is told", ids(warning.check(held, computer(99, 95, 90), OTHERS, 120 * SECOND)), "processor")
check("no limits, no warnings", ids(warning.check(warning.new(), computer(100, 100, 120), {}, 0)), "")

testing.finish()
