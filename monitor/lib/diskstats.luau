--!strict
-- What the disks read and wrote, from two readings of /proc/diskstats.

export type Moved = { read: number, written: number }
export type MovedByDisk = { [string]: Moved? } -- bytes since the computer started

local SECTOR = 512 -- bytes, whatever the disk's own sectors are
local LINE = "%d+%s+%d+%s+(%S+) %d+ %d+ (%d+) %d+ %d+ %d+ (%d+)"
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

  for disk, read, written in string.gmatch(diskstats, LINE) do
    if isCounted[disk] then
      moved[disk] = { read = (tonumber(read) or 0) * SECTOR, written = (tonumber(written) or 0) * SECTOR }
    end
  end

  return moved
end

-- Bytes per second between two readings. A disk that was plugged in between them starts at zero.
function M.rate(before: MovedByDisk, after: MovedByDisk, seconds: number): Moved
  local total: Moved = { read = 0, written = 0 }

  if seconds <= 0 then
    return total
  end

  for disk, now in after do
    local last = before[disk]

    if now and last then
      total.read += math.max(now.read - last.read, 0) / seconds
      total.written += math.max(now.written - last.written, 0) / seconds
    end
  end

  return total
end

return table.freeze(M)
