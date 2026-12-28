--!strict
-- The disk under a filesystem, as /sys/block tells it.

local diskstats = require("../lib/diskstats.luau")

export type Disk = {
  source: string,
  names: { string }, -- in /proc/diskstats. More than one under a RAID or a volume of LVM
  model: string?,
  sensor: string?, -- path of its temperature
}

local BLOCK = "/sys/block"
local MILLIDEGREES = 1000
local DEEPEST = 4 -- LVM over LUKS over RAID over the disks

local M = {}

local function firstLine(path: string): string?
  local line = string.match(noctalia.readFile(path) or "", "^%s*([^\n]-)%s*\n")
  return if line ~= "" then line else nil
end

-- /dev/mapper/root is dm-0 in /sys/block, and only dm-0 knows that name.
local function blockName(source: string, blocks: { string }): string
  local mapped = string.match(source, "^/dev/mapper/(.+)$")

  for _, block in if mapped then blocks else {} do
    if firstLine(`{BLOCK}/{block}/dm/name`) == mapped then
      return block
    end
  end

  return string.match(source, "[^/]+$") or source
end

local function addDisks(names: { string }, device: string, blocks: { string }, depth: number)
  local disk = diskstats.wholeDisk(device, blocks)

  if disk == nil or depth > DEEPEST then
    return
  elseif diskstats.isPhysical(disk) then
    if not table.find(names, disk) then
      table.insert(names, disk)
    end

    return
  end

  for _, slave in noctalia.listDir(`{BLOCK}/{disk}/slaves`) or {} do
    addDisks(names, slave, blocks, depth + 1)
  end
end

local function matching(folder: string, pattern: string): { string }
  local paths: { string } = {}

  for _, name in noctalia.listDir(folder) or {} do
    if string.find(name, pattern) then
      table.insert(paths, `{folder}/{name}`)
    end
  end

  return paths
end

-- A SATA disk has it one folder below an NVMe one, and an NVMe disk that takes several controllers has it in them.
local function findSensor(device: string): string?
  local folders = matching(device, "^nvme%d+$")
  table.insert(folders, device)
  table.insert(folders, `{device}/hwmon`)

  for _, folder in folders do
    for _, monitor in matching(folder, "^hwmon%d+$") do
      local path = `{monitor}/temp1_input`

      if noctalia.fileExists(path) then
        return path
      end
    end
  end

  return nil
end

-- Reading the sensor of a disk that turns can keep it awake.
local function sensorOf(name: string): string?
  local isTurning = firstLine(`{BLOCK}/{name}/queue/rotational`) == "1"
  return if isTurning then nil else findSensor(`{BLOCK}/{name}/device`)
end

function M.find(source: string): Disk
  local blocks = noctalia.listDir(BLOCK) or {}
  local names: { string } = {}
  addDisks(names, blockName(source, blocks), blocks, 1)
  local first = names[1]

  if first == nil then
    return { source = source, names = names }
  end

  local device = `{BLOCK}/{first}/device`

  return {
    source = source,
    names = names,
    model = firstLine(`{device}/model`) or firstLine(`{device}/name`) or first,
    sensor = sensorOf(first),
  }
end

function M.celsius(disk: Disk): number?
  local value = if disk.sensor then tonumber(firstLine(disk.sensor)) else nil
  return if value then value / MILLIDEGREES else nil
end

return table.freeze(M)
