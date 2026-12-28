--!strict
-- What the disks read and wrote, from two readings of /proc/diskstats.

export type Moved = { read: number, written: number, busyMs: number }
export type Rate = { read: number, written: number, activity: number }
export type MovedByDisk = { [string]: Moved? } -- since the computer started, in bytes

local SECOND = 1000
local SECTOR = 512 -- bytes, whatever the disk's own sectors are
local LINE = "%d+%s+%d+%s+(%S+) %d+ %d+ (%d+) %d+ %d+ %d+ (%d+) %d+ %d+ (%d+)"
-- Memory, images and layers over a disk that is already counted.
local VIRTUAL = { "^loop", "^ram", "^zram", "^dm%-", "^md", "^sr" }
-- Images that are always full by design.
local READ_ONLY: { [string]: boolean? } = { cramfs = true, erofs = true, iso9660 = true, squashfs = true, udf = true }

local M = {}

function M.isPhysical(disk: string): boolean
  for _, pattern in VIRTUAL do
    if string.find(disk, pattern) then
      return false
    end
  end

  return true
end

function M.isWritable(filesystem: string): boolean
  return READ_ONLY[filesystem] == nil
end

-- Of whole disks only, since a partition repeats what its disk counts. `disks` are the names in /sys/block.
function M.parse(diskstats: string, disks: { string }): MovedByDisk
  local isCounted: { [string]: boolean? } = {}

  for _, disk in disks do
    isCounted[disk] = M.isPhysical(disk)
  end

  local moved: MovedByDisk = {}

  for disk, read, written, busy in string.gmatch(diskstats, LINE) do
    if isCounted[disk] then
      moved[disk] = {
        read = (tonumber(read) or 0) * SECTOR,
        written = (tonumber(written) or 0) * SECTOR,
        busyMs = tonumber(busy) or 0,
      }
    end
  end

  return moved
end

-- The name in `disks` of the one that a device like nvme0n1p2 is a part of.
function M.wholeDisk(device: string, disks: { string }): string?
  for _, disk in disks do
    -- After a number, a partition starts with a `p`: nvme0n12 is not a part of nvme0n1.
    local partition = if string.find(disk, "%d$") then "^p%d+$" else "^%d+$"
    local isPart = string.sub(device, 1, #disk) == disk and string.find(string.sub(device, #disk + 1), partition)

    if device == disk or isPart then
      return disk
    end
  end

  return nil
end

-- Per second between two readings of `disks` together, as busy as the busiest of them. One that was plugged in between the
-- readings starts at zero.
function M.rate(before: MovedByDisk, after: MovedByDisk, seconds: number, disks: { string }): Rate
  local total: Rate = { read = 0, written = 0, activity = 0 }

  if seconds <= 0 then
    return total
  end

  for _, disk in disks do
    local last, now = before[disk], after[disk]

    if now and last then
      total.read += math.max(now.read - last.read, 0) / seconds
      total.written += math.max(now.written - last.written, 0) / seconds
      local activity = (now.busyMs - last.busyMs) / (seconds * SECOND)
      total.activity = math.max(total.activity, math.min(activity, 1))
    end
  end

  return total
end

return table.freeze(M)
