--!strict
-- Runs headphonesd: installs it when asked, keeps it running, reads what it writes and hands it the settings one at a time.

local changes = require("../lib/changes.luau")
local client = require("../lib/client.luau")
local headset = require("../lib/headset.luau")
local installer = require("./installer.luau")
local shell = require("../lib/shell.luau")

type Headset = headset.Headset

export type Runner = {
  program: client.Program,
  path: string, -- of the program that runs
  isChecked: boolean, -- the program is of the source that this plugin has
  problem: client.Problem?,
  headsets: { Headset }, -- as the program last wrote them
  changes: { changes.Change },
  refused: string?,
  refusedUntil: number,
  startAt: number, -- math.huge while it runs or is installed
  retryMs: number,
  onChange: () -> (),
}

local PROGRAM = "headphonesd" -- in PATH
local ERROR = "headphonesd: "
local LOOK_MS = 5000 -- between two looks for a program that is not installed
local FIRST_RETRY_MS, LAST_RETRY_MS = 2000, 60000
local REFUSED_MS = 8000 -- on screen
local SEND_MS = 40000 -- longer than the program waits for the headphones

local M = {}

function M.new(onChange: () -> ()): Runner
  return {
    program = "starting",
    path = PROGRAM,
    isChecked = false,
    headsets = {},
    changes = {},
    refusedUntil = 0,
    startAt = 0,
    retryMs = FIRST_RETRY_MS,
    onChange = onChange,
  }
end

local function onEnd(self: Runner, code: any)
  noctalia.log(`headphones: {PROGRAM} ended with {code}, next try in {self.retryMs // 1000} s`)
  self.program, self.headsets, self.changes = "stopped", {}, {}
  self.startAt = noctalia.nowMs() + self.retryMs
  self.retryMs = math.min(2 * self.retryMs, LAST_RETRY_MS)
  self.onChange()
end

local function onLine(self: Runner, line: string)
  -- Why it ends. Its other messages have the address of the headphones.
  if string.sub(line, 1, #ERROR) == ERROR then
    noctalia.log(`headphones: {line}`)

    return
  end

  local decoded = noctalia.json.decode(line)

  if type(decoded) == "table" and decoded.exit then
    onEnd(self, decoded.exit)

    return
  end

  local headsets = headset.parse(decoded)

  if headsets then
    self.program, self.headsets, self.retryMs = "running", headsets, FIRST_RETRY_MS
    changes.removeDone(self.changes)
    self.onChange()
  end
end

function M.install(self: Runner)
  if self.startAt == math.huge then
    return
  end

  local before = self.program
  self.startAt = math.huge
  local isAccepted = installer.run(function()
    self.program = "installing"
    self.onChange()
  end, function(problem)
    self.program = if problem then before else "starting"
    self.startAt, self.isChecked, self.problem = 0, true, problem
    self.onChange()
  end)

  if not isAccepted then
    self.startAt, self.isChecked, self.problem = 0, true, "failed"
  end

  self.onChange()
end

local function start(self: Runner)
  local path = installer.find()

  if path == nil then
    self.startAt = noctalia.nowMs() + LOOK_MS

    if self.program ~= "missing" then
      self.program = "missing"
      self.onChange()
    end

    return
  end

  if installer.isOwn(path) and not self.isChecked then
    M.install(self)

    return
  end

  self.path, self.startAt = path, math.huge
  local isAccepted = noctalia.runStream(shell.stream({ path, "run" }), function(line)
    onLine(self, line)
  end)

  if not isAccepted then
    onEnd(self, "no stream")
  end
end

-- Calls `onDone` with whether the headphones did it.
local function send(
  self: Runner,
  address: string,
  action: client.Action,
  change: changes.Change?,
  onDone: (boolean) -> ()
)
  local command: { [string]: any } = { address = address, ["do"] = action }

  if change then
    command.key, command.value = change.key, change.value
  end

  local isAccepted = noctalia.runAsync({ self.path, "send", noctalia.json.encode(command) :: string }, function(result)
    if result.exitCode ~= 0 then
      noctalia.log(`headphones: {action} {if change then change.key else ""}: {result.stderr}`)
    end

    onDone(result.exitCode == 0 and not result.timedOut)
  end, SEND_MS)

  if not isAccepted then
    onDone(false)
  end
end

local function sendNext(self: Runner)
  local change = changes.next(self.changes)

  if change == nil then
    return
  end

  change.isSent = true
  send(self, change.address, "set", change, function(isDone)
    if isDone then
      -- What the headphones say may still be on its way, so the change stays for a moment.
      change.isDone = true
    else
      changes.remove(self.changes, change)
      self.refused, self.refusedUntil = change.key, noctalia.nowMs() + REFUSED_MS
    end

    self.onChange()
    sendNext(self)
  end)
end

function M.set(self: Runner, address: string, key: string, value: any)
  changes.add(self.changes, { address = address, key = key, value = value })
  self.refused = nil
  self.onChange()
  sendNext(self)
end

function M.act(self: Runner, address: string, action: client.Action)
  self.refused = nil
  self.onChange()
  send(self, address, action, nil, function(isDone)
    -- When it worked, the status of the headphones says so.
    if not isDone then
      self.refused, self.refusedUntil = action, noctalia.nowMs() + REFUSED_MS
      self.onChange()
    end
  end)
end

function M.tick(self: Runner)
  local now = noctalia.nowMs()

  if now >= self.startAt then
    start(self)
  end

  local isRefusedOver = self.refused ~= nil and now >= self.refusedUntil

  if isRefusedOver then
    self.refused = nil
  end

  if changes.removeDone(self.changes) or isRefusedOver then
    self.onChange()
  end
end

return table.freeze(M)
