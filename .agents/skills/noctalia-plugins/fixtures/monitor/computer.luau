--!strict
-- An invented computer, in place of monitor/service/computer.luau. It ends no process.

type Program = { app: string, count: number, megabytes: number, use: (moment: number) -> number, names: { string } }
type Computer = { moment: number, wanted: string }

local SCENARIO: string = "__SCENARIO__" -- setup.sh writes it
local MB, GB = 1024 ^ 2, 1024 ^ 3
local START = 1690 -- some time after a rendering, a download and a build
local PERIOD = 1700
local POINTS = 120
local CORES = if SCENARIO == "small" then 4 else 12

-- Between 0 and 1, without a visible period.
local function wave(moment: number, seed: number): number
  return 0.5
    + 0.28 * math.sin(moment / 11 + seed)
    + 0.14 * math.sin(moment / 4.3 + seed * 2.7)
    + 0.08 * math.sin(moment / 1.9 + seed * 5.1)
end

-- Between -1 and 1, and the same at every run.
local function noise(moment: number, seed: number): number
  local x = math.sin(moment * 12.9898 + seed * 78.233) * 43758.5453

  return 2 * (x - math.floor(x)) - 1
end

local function burst(moment: number, from: number, to: number): number
  local x = moment % PERIOD
  local edge = math.clamp((x - from) / 6, 0, 1) * math.clamp((to - x) / 6, 0, 1)

  return edge * (0.86 + 0.1 * math.sin(moment / 3) + 0.14 * noise(moment, from))
end

local function steady(base: number, extra: number, seed: number): (moment: number) -> number
  return function(moment)
    return base + extra * wave(moment, seed)
  end
end

local function build(moment: number): number
  return if SCENARIO == "busy" then 1 else burst(moment, 1624, 1668)
end

local PROGRAMS: { Program } = {
  {
    app = "firefox",
    count = 9,
    megabytes = 2480,
    use = function(moment)
      return 0.03 + 0.05 * wave(moment, 1) + 0.09 * burst(moment, 1570, 1600)
    end,
    names = { "firefox", "Isolated Web Co", "WebExtensions", "RDD Process" },
  },
  {
    app = "rustc",
    count = 6,
    megabytes = 1910,
    use = function(moment)
      return 0.004 + (if SCENARIO == "busy" then 0.8 else 0.42) * build(moment)
    end,
    names = { "rustc", "rustc", "ld.lld" },
  },
  {
    app = "code",
    count = 7,
    megabytes = 1640,
    use = steady(0.015, 0.035, 4),
    names = { "code", "code", "rust-analyzer" },
  },
  {
    app = "blender",
    count = 1,
    megabytes = 1220,
    use = function(moment)
      return 0.01 + 0.03 * wave(moment, 9) + 0.16 * burst(moment, 1500, 1556)
    end,
    names = { "blender" },
  },
  { app = "steam", count = 4, megabytes = 560, use = steady(0.004, 0.006, 2), names = { "steam", "steamwebhelper" } },
  { app = "spotify", count = 3, megabytes = 420, use = steady(0.008, 0.006, 8), names = { "spotify" } },
  { app = "obsidian", count = 3, megabytes = 380, use = steady(0.002, 0.003, 3), names = { "obsidian" } },
  { app = "postgres", count = 6, megabytes = 270, use = steady(0.004, 0, 1), names = { "postgres" } },
  { app = "noctalia", count = 1, megabytes = 176, use = steady(0.006, 0.004, 7), names = { "noctalia" } },
  { app = "syncthing", count = 1, megabytes = 142, use = steady(0.001, 0.004, 12), names = { "syncthing" } },
  { app = "foot", count = 3, megabytes = 84, use = steady(0.001, 0.002, 10), names = { "foot", "bash" } },
  { app = "pipewire", count = 2, megabytes = 38, use = steady(0.004, 0, 1), names = { "pipewire", "wireplumber" } },
  { app = "systemd", count = 2, megabytes = 31, use = steady(0.0005, 0, 1), names = { "systemd" } },
}

local USERS: { [string]: string? } = { postgres = "postgres", systemd = "root" }

local M = {}

local function programUse(index: number, moment: number): number
  local change = 1 + 0.5 * noise(moment, index) + 0.35 * noise(moment // 3, index + 40)

  return PROGRAMS[index].use(moment) * change
end

local function processorUse(moment: number): number
  local use = 0.012

  for index in PROGRAMS do
    use += programUse(index, moment)
  end

  return math.min(use, 0.99)
end

local function received(moment: number): number
  return (0.3 + 1.2 * wave(moment, 21) ^ 3 + 38 * burst(moment, 1570, 1600)) * MB
end

local function sent(moment: number): number
  return (0.05 + 0.4 * wave(moment, 17) ^ 3 + 1.4 * burst(moment, 1570, 1600)) * MB
end

local function mounts(wanted: string)
  local list = {
    { path = "/", filesystem = "btrfs", usedBytes = 412 * GB, totalBytes = 931 * GB },
    { path = "/home", filesystem = "ext4", usedBytes = 1204 * GB, totalBytes = 1863 * GB },
    { path = "/mnt/backup", filesystem = "xfs", usedBytes = 3440 * GB, totalBytes = 3726 * GB },
  }

  if SCENARIO == "small" then
    return { list[1] }
  end

  for index, mount in list do
    if mount.path == wanted then
      table.insert(list, 1, table.remove(list, index) :: any)
      break
    end
  end

  return list
end

function M.follow(self: Computer, wanted: string)
  self.wanted = wanted
end

function M.sample(self: Computer)
  local moment = self.moment
  local use = processorUse(moment)
  local cores: { number } = {}
  self.moment += 1

  for core = 1, CORES do
    local change = 0.45 + 1.1 * wave(moment * 1.7, core * 1.9) + 0.4 * noise(moment, core + 90)
    cores[core] = math.clamp(use * change, 0.01, 1)
  end

  local graphics = {
    use = 0.06 + 0.1 * wave(moment, 13) + (if SCENARIO == "busy" then 0.6 else 0),
    celsius = 41 + 2 * wave(moment, 8),
    usedBytes = 2.1 * GB,
    totalBytes = 12 * GB,
  }

  return {
    uptimeSeconds = 280000 + moment * 2,
    processor = {
      model = "AMD Ryzen 5 7600",
      use = use,
      cores = cores,
      celsius = 44 + 38 * use,
      megahertz = 3800 + 1300 * use,
      load = use * CORES,
    },
    memory = {
      totalBytes = 32 * GB,
      usedBytes = (11.2 + 1.1 * wave(moment / 3, 2) + (if SCENARIO == "busy" then 9 else 0)) * GB,
      cacheBytes = 9.6 * GB,
      swapTotalBytes = 8 * GB,
      swapUsedBytes = 0.42 * GB,
    },
    graphics = if SCENARIO == "small" then nil else graphics,
    network = {
      received = received(moment),
      sent = sent(moment),
      link = {
        interface = "enp5s0",
        address = "192.0.2.24",
        megabits = 1000,
        receivedBytes = 41.3 * GB + moment * MB,
        sentBytes = 6.8 * GB + moment * MB / 8,
      },
    },
    disks = {
      read = (0.4 + 5 * wave(moment, 31) ^ 4 + 60 * build(moment)) * MB,
      written = (0.8 + 7 * wave(moment, 14) ^ 4 + 120 * build(moment)) * MB,
      activity = math.min(0.02 + 0.2 * wave(moment, 14) ^ 4 + 0.7 * build(moment), 1),
      model = "Samsung SSD 990 PRO 1TB",
      celsius = 38 + 3 * wave(moment, 5),
      mounts = mounts(self.wanted),
    },
  }
end

-- With a past, so that the graphs are full from the start.
function M.new(wanted: string): Computer
  local self: Computer = { moment = START - POINTS, wanted = wanted }
  local history: { [string]: { number } } =
    { processor = {}, memory = {}, graphics = {}, received = {}, sent = {}, read = {}, written = {} }

  for _ = 1, POINTS do
    local past = M.sample(self)
    table.insert(history.processor, past.processor.use)
    table.insert(history.memory, past.memory.usedBytes / past.memory.totalBytes)
    table.insert(history.graphics, if past.graphics then past.graphics.use else 0)
    table.insert(history.received, past.network.received)
    table.insert(history.sent, past.network.sent)
    table.insert(history.read, past.disks.read)
    table.insert(history.written, past.disks.written)
  end

  noctalia.state.set("service.history", history)

  return self
end

function M.listProcesses(
  self: Computer,
  _queue: any,
  _coreCount: number,
  onDone: (processes: { any }, threadCount: number) -> ()
)
  local processes: { any } = {}
  local threadCount = 0

  for index, program in PROGRAMS do
    local use = programUse(index, self.moment - 1)
    local sum = 0

    for i = 1, program.count do
      sum += 1 / i ^ 1.1
    end

    for i = 1, program.count do
      local part = 1 / i ^ 1.1 / sum -- the first process does most of the work
      local threads = 6 + (index * 7 + i * 5) % 31
      threadCount += threads
      table.insert(processes, {
        pid = 1000 + index * 317 + (i - 1) * 13,
        start = "0",
        name = program.names[math.min(i, #program.names)],
        app = program.app,
        command = `/usr/bin/{program.app}`,
        user = USERS[program.app] or "ana",
        threads = threads,
        memory = program.megabytes * MB * part,
        cpu = use * part,
      })
    end
  end

  -- The service expects the answer later, as from a command.
  return noctalia.runAsync({ "true" }, function()
    onDone(processes, threadCount)
  end)
end

function M.finish(_targets: { any }, _signal: string, onDone: (isDone: boolean) -> ())
  onDone(true)
end

return table.freeze(M)
