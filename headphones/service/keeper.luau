--!strict
-- Keeps the controls of one paired pair of headphones connected while it plays on this computer. One coroutine does
-- everything in turn, so two things never talk to the headphones at once.

local bus = require("./bus.luau")
local capsule = require("./capsule.luau")
local changes = require("../lib/changes.luau")
local clock = require("../shared/clock.luau")
local flow = require("../shared/flow.luau")
local h3pro = require("./h3pro.luau")
local headset = require("../lib/headset.luau")
local link = require("./link.luau")
local log = require("../lib/log.luau")
local session = require("./session.luau")
local tree = require("../lib/tree.luau")

export type Model = {
  NAME: string,
  FEATURES: headset.Features,
  open: (context: link.Context, audio: string, address: string) -> session.Session,
}

export type Keeper = {
  path: string,
  model: Model,
  onChange: () -> (),
  event: flow.Event,
  status: headset.Status,
  problem: link.Reason?,
  session: session.Session?,
  changes: { changes.Change },
  refused: string?,
  isReleased: boolean,
  isRemoved: boolean,
  isAsked: boolean, -- to try again now
  restartEnds: number,
}

local AUDIO_MS = 1500 -- the audio connects first
local REFRESH_MS = 120000
local RESTART_MS = 45000
local FIRST_RETRY_MS, LAST_RETRY_MS = 2000, 60000
local QUIET_FAILURES = 1
local REFUSED_MS = 6000

-- Only these exact names: similar ones are other models.
local MODELS: { Model } = { h3pro :: Model, capsule :: Model }

local M = {}

function M.modelOf(name: any): Model?
  if type(name) == "string" then
    for _, model in MODELS do
      if string.lower(model.NAME) == string.lower(noctalia.string.trim(name)) then
        return model
      end
    end
  end

  return nil
end

local function isConnected(self: Keeper): boolean
  return bus.get(self.path, tree.DEVICE, "Connected") == true
end

local function isWanted(self: Keeper): boolean
  return isConnected(self) and not self.isReleased and not self.isRemoved
end

local function restartLeft(self: Keeper): number
  return math.max(0, self.restartEnds - noctalia.nowMs())
end

local function setStatus(self: Keeper, status: headset.Status, problem: link.Reason?)
  if self.status ~= status then
    log.info(`{self.model.NAME}: {status}`)
  end

  self.status, self.problem = status, problem
  self.onChange()
end

local function idleStatus(self: Keeper): headset.Status
  if self.isReleased then
    return "released"
  end

  return if restartLeft(self) > 0 then "restarting" else "away"
end

local function refuse(self: Keeper, key: string)
  self.refused = key
  self.onChange()

  clock.after(REFUSED_MS, function()
    self.refused = nil
    self.onChange()
  end)
end

local function applyNext(self: Keeper, open: session.Session, change: changes.Change)
  local restarts = table.find(open.restarts(), change.key) ~= nil

  if restarts then
    self.restartEnds = noctalia.nowMs() + RESTART_MS
  end

  change.isSent = true
  local isDone, problem = pcall(open.apply, change.key, change.value)
  changes.remove(self.changes, change)

  if isDone then
    self.restartEnds = 0 -- they stayed
    self.onChange()
  elseif link.reasonOf(problem) == "refused" or link.reasonOf(problem) == "silent" then
    self.restartEnds = 0
    refuse(self, change.key)
  else
    error(problem, 0)
  end
end

-- Stays until the headphones leave.
local function serve(self: Keeper, open: session.Session)
  local refreshAt = noctalia.nowMs() + REFRESH_MS

  while isWanted(self) and open.isOpen() do
    local change = self.changes[1]
    local left = refreshAt - noctalia.nowMs()

    if change then
      applyNext(self, open, change)
    elseif open.isDue() then
      open.attend()
    elseif left <= 0 then
      open.refresh()
      refreshAt = noctalia.nowMs() + REFRESH_MS
    else
      flow.wait(self.event, left)
    end
  end
end

-- Returns why the controls could not be had. Nothing when they were, or are no longer wanted.
local function hold(self: Keeper): link.Reason?
  local context: link.Context = {
    event = self.event,
    onState = self.onChange,
    isWanted = function()
      return isWanted(self)
    end,
  }

  local isOpened, opened = pcall(function()
    link.pause(context, AUDIO_MS)

    return self.model.open(context, self.path, bus.get(self.path, tree.DEVICE, "Address"))
  end)

  if not isOpened then
    if link.reasonOf(opened) == nil then
      log.error(tostring(opened))
    end

    return if isWanted(self) then link.reasonOf(opened) or "closed" else nil
  end

  self.session, self.restartEnds = opened, 0
  setStatus(self, "ready")

  local isDone, problem = pcall(serve, self, opened)

  if not isDone and link.reasonOf(problem) == nil then
    log.error(tostring(problem))
  end

  self.session = nil
  table.clear(self.changes)
  opened.close()

  return nil
end

local function waitUnwanted(self: Keeper)
  while isWanted(self) and not self.isAsked do
    flow.wait(self.event)
  end
end

local function run(self: Keeper)
  local retryMs, failures = FIRST_RETRY_MS, 0

  while not self.isRemoved do
    self.isAsked = false

    if not isWanted(self) then
      retryMs, failures = FIRST_RETRY_MS, 0
      setStatus(self, idleStatus(self))

      local left = restartLeft(self)
      flow.wait(self.event, if left > 0 then left else nil)

      continue
    end

    if restartLeft(self) > 0 then
      setStatus(self, "restarting")
    elseif failures <= QUIET_FAILURES then
      setStatus(self, "connecting")
    end

    local problem = hold(self)

    if problem == nil then
      retryMs, failures = FIRST_RETRY_MS, 0
    elseif problem == "wrong_model" then
      setStatus(self, "unsupported", problem)
      waitUnwanted(self)
    else
      failures += 1
      log.warn(`{self.model.NAME}: no controls, {problem}`)

      if failures > QUIET_FAILURES and restartLeft(self) == 0 then
        setStatus(self, "failed", problem)
      end

      flow.till(self.event, function()
        return self.isAsked or not isWanted(self)
      end, retryMs)
      retryMs = if self.isAsked then FIRST_RETRY_MS else math.min(2 * retryMs, LAST_RETRY_MS)
      failures = if self.isAsked then 0 else failures
    end
  end
end

function M.new(path: string, model: Model, onChange: () -> ()): Keeper
  local self: Keeper = {
    path = path,
    model = model,
    onChange = onChange,
    event = flow.event(),
    status = "away",
    problem = nil,
    session = nil,
    changes = {},
    refused = nil,
    isReleased = false,
    isRemoved = false,
    isAsked = false,
    restartEnds = 0,
  }

  flow.run(function()
    run(self)
  end)

  return self
end

-- After any change of BlueZ. A release ends when the headphones leave.
function M.notice(self: Keeper)
  if not isConnected(self) then
    self.isReleased = false
  end

  flow.fire(self.event)
end

function M.remove(self: Keeper)
  self.isRemoved = true
  flow.fire(self.event)
end

-- Leaves the controls to another device until the headphones connect again.
function M.release(self: Keeper)
  self.isReleased = true
  flow.fire(self.event)
end

function M.resume(self: Keeper)
  self.isReleased, self.isAsked = false, true
  flow.fire(self.event)
end

function M.set(self: Keeper, key: string, value: any)
  if self.status ~= "ready" then
    refuse(self, key)

    return
  end

  changes.add(self.changes, { key = key, value = value })
  self.onChange()
  flow.fire(self.event)
end

function M.describe(self: Keeper): headset.Headset
  local open = self.session
  local connected = isConnected(self)
  local state: headset.State = { battery = {}, keys = {} }

  if open then
    state = changes.applied(self.changes, open.state)
  else
    -- The audio side knows a level too.
    local level = tonumber(bus.get(self.path, tree.BATTERY, "Percentage"))
    state.battery.main = if connected and level and level > 0 then { level = level, charging = false } else nil
  end

  return {
    address = tostring(bus.get(self.path, tree.DEVICE, "Address")),
    name = self.model.NAME,
    status = self.status,
    connected = connected,
    error = self.problem,
    features = self.model.FEATURES,
    restarts = if open then open.restarts() else {},
    state = state,
    refused = self.refused,
  }
end

return table.freeze(M)
