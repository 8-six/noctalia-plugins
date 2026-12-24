--!strict
-- Runs headphonesd: keeps it running, reads what it writes and hands it the settings one at a time.

local changes = require("../lib/changes.luau")
local client = require("../lib/client.luau")
local headset = require("../lib/headset.luau")

type Headset = headset.Headset

export type Runner = {
  program: client.Program,
  headsets: { Headset }, -- as the program last wrote them
  changes: { changes.Change },
  refused: string?,
  refusedUntil: number,
  startAt: number,
  retryMs: number,
  onChange: () -> (),
}

local PROGRAM = "headphonesd"
-- Nothing else tells that a stream ended. The text is constant.
local RUN = PROGRAM .. [[ run; printf '{"exit":%d}\n' "$?"]]
local LOOK_MS = 5000 -- between two looks for a program that is not installed
local FIRST_RETRY_MS, LAST_RETRY_MS = 2000, 60000
local REFUSED_MS = 8000 -- on screen
local SEND_MS = 40000 -- longer than the program waits for the headphones

local M = {}

function M.new(onChange: () -> ()): Runner
  return {
    program = "starting",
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

local function start(self: Runner)
  if not noctalia.commandExists(PROGRAM) then
    self.startAt = noctalia.nowMs() + LOOK_MS

    if self.program ~= "missing" then
      self.program = "missing"
      self.onChange()
    end

    return
  end

  self.startAt = math.huge
  local isAccepted = noctalia.runStream(RUN, function(line)
    onLine(self, line)
  end)

  if not isAccepted then
    onEnd(self, "no stream")
  end
end

-- Calls `onDone` with whether the headphones did it.
local function send(address: string, action: client.Action, change: changes.Change?, onDone: (boolean) -> ())
  local command: { [string]: any } = { address = address, ["do"] = action }

  if change then
    command.key, command.value = change.key, change.value
  end

  local isAccepted = noctalia.runAsync({ PROGRAM, "send", noctalia.json.encode(command) :: string }, function(result)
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
  send(change.address, "set", change, function(isDone)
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

-- The status that follows says how it went.
function M.act(address: string, action: client.Action)
  send(address, action, nil, function() end)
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
