--!strict
-- This computer: what /proc, `ps` and the shell say about it, and the signals that end its processes.

local client = require("../lib/client.luau")
local disk = require("./disk.luau")
local diskstats = require("../lib/diskstats.luau")
local memory = require("../lib/memory.luau")
local networks = require("./network.luau")
local process = require("../lib/process.luau")
local sample = require("../lib/sample.luau")
local turns = require("../shared/turns.luau")

-- What two readings need to be compared.
export type Computer = {
  clock: process.Clock,
  model: string,
  disks: { string }, -- in /sys/block
  wanted: string, -- where the main disk is mounted
  main: disk.Disk?,
  moved: diskstats.MovedByDisk,
  movedAt: number,
  ticks: process.TicksById,
  ticksAt: number,
}

type OnProcesses = (processes: { process.Process }, threadCount: number) -> ()

local SECOND = 1000
local PERCENT = 100

local M = {}

local function read(path: string): string
  return noctalia.readFile(path) or ""
end

-- `wanted` is where the main disk is mounted.
function M.new(wanted: string): Computer
  local self: Computer = {
    clock = process.DEFAULT_CLOCK,
    model = string.match(read("/proc/cpuinfo"), "model name%s*:%s*([^\n]+)") or "CPU",
    disks = {},
    wanted = wanted,
    moved = {},
    movedAt = 0,
    ticks = {},
    ticksAt = 0,
  }

  noctalia.runAsync({ "getconf", "-a" }, function(result)
    if result.exitCode == 0 then
      self.clock = process.clock(result.stdout)
    end
  end)

  return self
end

-- The wanted one first, and the source of that one.
local function mounts(wanted: string): ({ sample.Mount }, string?)
  local found: { sample.Mount } = {}
  local sources: { string } = {}

  for _, mount in noctalia.diskMounts() do
    local usage = noctalia.diskStats(mount.path)

    if usage and usage.totalBytes > 0 and usage.freeBytes > 0 and diskstats.isWritable(mount.filesystem) then
      local index = if mount.path == wanted then 1 else #found + 1
      table.insert(sources, index, mount.source)
      table.insert(found, index, {
        path = mount.path,
        filesystem = mount.filesystem,
        usedBytes = usage.totalBytes - usage.freeBytes,
        totalBytes = usage.totalBytes,
      })
    end
  end

  return found, sources[1]
end

local function disks(self: Computer, isPanelOpen: boolean): sample.Disks
  local found, source = mounts(self.wanted)

  if source and (self.main == nil or self.main.source ~= source) then
    self.main = disk.find(source)
  end

  self.disks = noctalia.listDir("/sys/block") or {} -- each time, since a disk can be plugged in
  local main = self.main
  local now = noctalia.nowMs()
  local moved = diskstats.parse(read("/proc/diskstats"), self.disks)
  -- Without a disk of its own, as over a network block device, the numbers are of all of them.
  local names = if main and #main.names > 0 then main.names else self.disks
  local rate = diskstats.rate(self.moved, moved, (now - self.movedAt) / SECOND, names)
  self.moved, self.movedAt = moved, now

  return {
    read = rate.read,
    written = rate.written,
    activity = rate.activity,
    model = if main then main.model else nil,
    -- Asking a sleeping disk for it wakes it.
    celsius = if main and isPanelOpen then disk.celsius(main) else nil,
    mounts = found,
  }
end

local function cores(): { number }
  local uses: { number } = {}

  for i, percent in noctalia.cpuCores() or {} do
    uses[i] = percent / PERCENT
  end

  return uses
end

local function graphics(stats: SystemStats): sample.Graphics?
  local gpu = stats.gpu

  if gpu.usagePercent == nil and gpu.tempC == nil and gpu.vramTotalBytes == nil then
    return nil
  end

  return {
    use = if gpu.usagePercent then gpu.usagePercent / PERCENT else nil,
    celsius = gpu.tempC,
    usedBytes = gpu.vramUsedBytes,
    totalBytes = gpu.vramTotalBytes,
  }
end

function M.follow(self: Computer, wanted: string)
  self.wanted = wanted
end

-- nil while the shell's own monitor is off.
function M.sample(self: Computer, isPanelOpen: boolean): sample.Sample?
  local stats = noctalia.systemStats()

  if stats == nil then
    return nil
  end

  return {
    uptimeSeconds = tonumber(string.match(read("/proc/uptime"), "^[%d%.]+")) or 0,
    processor = {
      model = self.model,
      use = stats.cpu.usagePercent / PERCENT,
      cores = cores(),
      celsius = stats.cpu.tempC,
      megahertz = stats.cpu.freqMhz,
      load = stats.loadAvg[1] or 0,
    },
    memory = memory.parse(read("/proc/meminfo")),
    graphics = graphics(stats),
    network = {
      received = stats.net.rxBytesPerSec,
      sent = stats.net.txBytesPerSec,
      link = if isPanelOpen then networks.link() else nil,
    },
    disks = disks(self, isPanelOpen),
  }
end

-- Returns whether the reading started. Without that, neither of the two runs.
function M.listProcesses(
  self: Computer,
  queue: turns.Turns,
  coreCount: number,
  onDone: OnProcesses,
  onError: turns.OnError
): boolean
  return noctalia.runAsync(process.COMMAND, function(result)
    local now = noctalia.nowMs()
    local step = process.reader(result.stdout, self.clock, self.ticks, (now - self.ticksAt) / SECOND, coreCount)

    turns.add(queue, function()
      local reading = step()

      if reading == nil then
        return true
      end

      self.ticks, self.ticksAt = reading.ticks, now
      onDone(reading.processes, reading.threadCount)

      return false
    end, onError)
  end)
end

-- Whether the pid still belongs to the process that was picked.
local function isAlive(target: client.Target): boolean
  local stat = noctalia.readFile(`/proc/{target.pid}/stat`)

  return stat ~= nil and process.startOf(stat) == target.start
end

-- One at a time, since the host runs 8 commands at once and an app can have more processes. `onDone` gets false when
-- one of them refused the signal.
function M.finish(targets: { client.Target }, signal: client.Signal, onDone: (isDone: boolean) -> ())
  local hasFailed = false

  local function continueFrom(index: number)
    local target = targets[index]

    if target == nil then
      onDone(not hasFailed)
      return
    elseif not isAlive(target) then
      continueFrom(index + 1)
      return
    end

    local isAccepted = noctalia.runAsync({ "kill", `-{signal}`, tostring(target.pid) }, function(result)
      -- It may have ended by itself in between, which is what was asked.
      hasFailed = hasFailed or (result.exitCode ~= 0 and isAlive(target))
      continueFrom(index + 1)
    end)

    if not isAccepted then
      onDone(false)
    end
  end

  continueFrom(1)
end

return table.freeze(M)
