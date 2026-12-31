--!strict
-- [[service]] Samples the computer, keeps the history, warns, and ends the processes the panel asks for.

local client = require("./lib/client.luau")
local computer = require("./service/computer.luau")
local histories = require("./lib/history.luau")
local icons = require("./service/icons.luau")
local keys = require("./lib/keys.luau")
local maindisk = require("./lib/maindisk.luau")
local process = require("./lib/process.luau")
local sample = require("./lib/sample.luau")
local turns = require("./shared/turns.luau")
local warnings = require("./service/warnings.luau")

local SECOND = 1000
local DEFAULT_INTERVAL = 2
-- Samples between two lists of processes with the panel closed. Its first list then has something to compare with.
local IDLE_EVERY = 5
local LISTING_MS = 15000 -- a list that takes longer is not coming, and the next sample asks again

local ASKED_MS = 15000 -- how long the launcher goes on hearing of the processes

local queue = turns.new(DEFAULT_INTERVAL * SECOND)
local machine = computer.new(maindisk.path())
local history = client.history() -- outlives a restart of the service
local found = icons.new()
local processes: { process.Process } = {}
local threadCount = 0
local sampleCount = 0
local listingUntil = 0 -- while a list is being read
local isPanelOpen = client.isPanelOpen()
local askedUntil = 0
local warned = warnings.new()

local function publish(current: sample.Sample?)
  if current then
    warnings.check(warned, current)
    histories.add(history, current)
    noctalia.state.set(keys.HISTORY, history)
  end

  local snapshot: sample.Snapshot = { sample = current, processCount = #processes, threadCount = threadCount }
  noctalia.state.set(keys.SNAPSHOT, snapshot)
end

local function onProcesses(list: { process.Process }, threads: number)
  processes, threadCount = list, threads

  if isPanelOpen or noctalia.nowMs() < askedUntil then
    noctalia.state.set(keys.PROCESSES, list)
  end
end

local function take()
  local current = computer.sample(machine, isPanelOpen)
  local isDue = isPanelOpen or sampleCount % IDLE_EVERY == 0
  sampleCount += 1

  if current and isDue and noctalia.nowMs() >= listingUntil then
    -- The numbers wait for the list, so that both change together.
    local isStarted = computer.listProcesses(machine, queue, #current.processor.cores, function(list, threads)
      -- Copying hundreds of processes to the panel takes a turn of its own.
      turns.add(queue, function()
        listingUntil = 0
        onProcesses(list, threads)
        publish(current)
      end)
    end, function()
      listingUntil = 0
      publish(current)
    end)

    if isStarted then
      listingUntil = noctalia.nowMs() + LISTING_MS
      return
    end
  end

  publish(current)
end

local function follow()
  local interval = tonumber(noctalia.getConfig("interval_seconds")) or DEFAULT_INTERVAL
  turns.rest(queue, interval * SECOND)
  -- Asking a sleeping GPU for its use keeps it awake.
  noctalia.setGpuMonitoring(isPanelOpen or noctalia.getConfig("gpu_history") ~= false)
end

local function onPanel()
  isPanelOpen = client.isPanelOpen()
  follow()

  if isPanelOpen then
    take()
  end
end

local function onCommand(command: client.Command)
  computer.finish(command.targets, command.signal, function(isDone)
    if not isDone then
      noctalia.notifyError(noctalia.tr("title"), noctalia.tr("finish.failed", { name = command.name }))
    end

    take()
  end)
end

function update()
  if not turns.run(queue) then
    icons.find(found, processes)
    take()
  end
end

local function onAsked()
  askedUntil = noctalia.nowMs() + ASKED_MS
  noctalia.state.set(keys.PROCESSES, processes)
end

-- A click on the notification of a warning.
function onWarning(_action: string, context: any)
  warnings.open(tostring(context or ""))
end

-- What another disk did is not the history of this one.
local function onDisk()
  local wanted = maindisk.path()

  if machine.wanted ~= wanted then
    computer.follow(machine, wanted)
    table.clear(history.read)
    table.clear(history.written)
    take()
  end
end

function onConfigChanged()
  follow()
  onDisk()
end

noctalia.state.watch(keys.PANEL_OPEN, onPanel)
noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.ASKED, onAsked)
noctalia.state.watch(keys.DISK, onDisk)
follow()
take()
