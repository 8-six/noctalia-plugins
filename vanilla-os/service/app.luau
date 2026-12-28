--!strict
-- The state of the service: what the system's files say, what the last commands answered, and the
-- snapshot both make for the other entries.

local abroot = require("../lib/abroot.luau")
local actions = require("../lib/actions.luau")
local files = require("./files.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")
local notices = require("./notices.luau")
local snapshot = require("../lib/snapshot.luau")
local store = require("./store.luau")

export type App = {
  memory: store.Memory,
  files: files.Files,
  isSupported: boolean,
  version: snapshot.Version?,
  system: snapshot.System?,
  isPrevious: boolean,
  isChecking: boolean,
  hasCheckFailed: boolean,
  nextCheckAt: number, -- not before, so that a check that fails is not repeated every minute
  isUpdating: boolean, -- an update asked for here
  isSwitching: boolean,
  isRestarting: boolean,
  savingSchedule: string?,
  failure: string?,
  published: string, -- the last snapshot, to publish only changes
}

local ABROOT = table.freeze({ "env", "LC_ALL=C", "pkexec", "abroot" })
local HOUR_MS = 3600000
local RETRY_MS = 900000
local SECOND_MS = 1000
local COMMAND_TIMEOUT_MS = 60000
local DISMISSED = 126 -- of pkexec
local UPDATE, ROLLBACK, SCHEDULE = "update", "rollback", "schedule"

local M = {}

function M.new(): App
  return {
    memory = store.load(),
    files = files.read(),
    isSupported = noctalia.commandExists("abroot") and noctalia.commandExists("pkexec"),
    version = nil,
    system = nil,
    isPrevious = false,
    isChecking = false,
    hasCheckFailed = false,
    nextCheckAt = 0,
    isUpdating = false,
    isSwitching = false,
    isRestarting = false,
    savingSchedule = nil,
    failure = nil,
    published = "",
  }
end

local function abrootCommand(...: string): { string }
  local command: { string } = table.clone(ABROOT) :: any

  for _, argument in { ... } do
    table.insert(command, argument)
  end

  return command
end

local function phase(app: App): snapshot.Phase
  return snapshot.phase({
    isSupported = app.isSupported,
    isSwitching = app.isSwitching,
    isRunning = app.files.isRunning or app.isUpdating,
    isFinalizing = app.files.isFinalizing,
    hasFinished = app.files.finishedAt ~= nil,
    isStopRequested = app.files.isStopRequested,
    isPrevious = app.isPrevious,
    hasFailed = app.failure ~= nil,
    hasUpdate = app.memory.hasUpdate,
  })
end

local function can(app: App, action: actions.Action): boolean
  return not app.isRestarting and actions.has(phase(app), action)
end

function M.publish(app: App)
  local schedule = files.schedule()
  local startedAt, finishedAt = app.memory.startedAt, app.files.finishedAt
  local current: snapshot.Snapshot = {
    phase = phase(app),
    isChecking = app.isChecking,
    hasCheckFailed = app.hasCheckFailed,
    isRestarting = app.isRestarting,
    isBlocked = app.files.isStopRequested,
    checkedAt = app.memory.checkedAt,
    startedAt = if startedAt and finishedAt == nil then startedAt * SECOND_MS else nil,
    tookMs = if startedAt and finishedAt then math.max(0, finishedAt - startedAt) * SECOND_MS else nil,
    failure = app.failure,
    version = app.version,
    system = app.system,
    schedule = app.savingSchedule or schedule,
    isSavingSchedule = app.savingSchedule ~= nil,
  }
  local encoded = noctalia.json.encode(current) or ""

  if encoded ~= app.published then
    app.published = encoded
    noctalia.state.set(keys.SNAPSHOT, current)
  end
end

-- An answer about another version says nothing about this one.
local function forgetOldCheck(app: App)
  local version = app.version

  if version and version.digest ~= app.memory.digest then
    app.memory.digest, app.memory.hasUpdate, app.memory.checkedAt = version.digest, nil, nil
    store.save(app.memory)
  end
end

local function readVersion(app: App)
  noctalia.runAsync(abrootCommand("status", "--json"), function(result)
    local status = if result.exitCode == 0 then noctalia.json.decode(result.stdout) else nil
    local version = abroot.version(status)

    if version == nil then
      noctalia.log(`vanilla-os: no answer from abroot status ({result.exitCode}): {result.stderr}`)
      return
    end

    app.version, app.system = version, abroot.system(status, files.kernel())
    forgetOldCheck(app)
    M.publish(app)
  end, COMMAND_TIMEOUT_MS)
end

-- `abroot rollback` has something to do only in the version before the current one.
local function readPrevious(app: App)
  noctalia.runAsync(abrootCommand("rollback", "--check-only"), function(result)
    app.isPrevious = result.exitCode == 0 and not result.timedOut
    M.publish(app)
  end, COMMAND_TIMEOUT_MS)
end

function M.readSystem(app: App)
  if app.isSupported then
    readVersion(app)
    readPrevious(app)
  end
end

function M.check(app: App)
  if app.isChecking or not can(app, "check") then
    return
  end

  app.isChecking = noctalia.runAsync(abrootCommand("upgrade", "--check-only"), function(result)
    local answer = if result.timedOut then nil else abroot.hasUpdate(result.exitCode, result.stdout)
    app.isChecking, app.hasCheckFailed = false, answer == nil

    if answer == nil then
      app.nextCheckAt = noctalia.nowMs() + RETRY_MS
      noctalia.log(`vanilla-os: the check failed: {abroot.failure(result.stdout) or `exit {result.exitCode}`}`)
    else
      app.failure = nil
      app.memory.hasUpdate, app.memory.checkedAt = answer, noctalia.nowMs()
      store.save(app.memory)
    end

    M.publish(app)
  end, COMMAND_TIMEOUT_MS)
  M.publish(app)
end

-- Whoever closed the question about the password knows why nothing happened.
local function tellFailure(key: string, exitCode: number, output: string)
  if exitCode ~= DISMISSED then
    noctalia.notifyError(noctalia.tr(key), abroot.failure(output))
  end
end

-- `--unblock` lifts the block that an earlier `--cancel` leaves.
function M.update(app: App)
  if not can(app, "update") then
    return
  end

  if jobs.start(UPDATE, abrootCommand("upgrade", "--unblock")) then
    app.isUpdating, app.failure, app.memory.notified = true, nil, nil
  end

  M.publish(app)
end

function M.cancel(app: App)
  if not can(app, "cancel") then
    return
  end

  noctalia.runAsync(abrootCommand("upgrade", "--cancel"), function(result)
    if result.exitCode ~= 0 then
      noctalia.log(`vanilla-os: cannot cancel: {abroot.failure(result.stdout) or result.exitCode}`)
      tellFailure("notify.cancel_failed", result.exitCode, result.stdout)
    end

    M.tick(app)
  end, COMMAND_TIMEOUT_MS)
end

function M.keep(app: App)
  if not can(app, "keep") then
    return
  end

  app.isSwitching = jobs.start(ROLLBACK, abrootCommand("rollback"))
  M.publish(app)
end

function M.restart(app: App)
  if not can(app, "restart") and not can(app, "back") then
    return
  end

  app.isRestarting = noctalia.runAsync({ "systemctl", "reboot" }, function(result)
    if result.exitCode ~= 0 then
      app.isRestarting = false
      M.publish(app)
      noctalia.notifyError(noctalia.tr("notify.restart_failed"), noctalia.string.trim(result.stderr))
    end
  end)
  M.publish(app)
end

function M.setSchedule(app: App, schedule: string)
  if app.savingSchedule or table.find(abroot.SCHEDULES :: { string }, schedule) == nil then
    return
  end

  if jobs.start(SCHEDULE, { "pkexec", "vso", "config", "set", "updates.schedule", schedule }) then
    app.savingSchedule = schedule
  end

  M.publish(app)
end

local function fail(app: App, message: string?)
  app.failure = message or ""
  notices.failed(app.memory)
end

local function endUpdate(app: App, result: jobs.Result)
  app.isUpdating = false

  if result.exitCode == 0 or app.files.isStopRequested then
    return
  end

  if abroot.hasUpdate(result.exitCode, result.output) == false then
    app.memory.hasUpdate, app.memory.checkedAt = false, noctalia.nowMs()
    store.save(app.memory)
    return
  end

  local message = abroot.failure(result.output)
  noctalia.log(`vanilla-os: the update failed ({result.exitCode}): {message}`)
  fail(app, message)
end

local function takeResults(app: App)
  local update = jobs.take(UPDATE)
  local rollback = jobs.take(ROLLBACK)
  local schedule = jobs.take(SCHEDULE)

  if update then
    endUpdate(app, update)
  end

  if rollback then
    app.isSwitching = false

    if rollback.exitCode ~= 0 then
      noctalia.log(`vanilla-os: the rollback failed: {abroot.failure(rollback.output)}`)
      tellFailure("notify.keep_failed", rollback.exitCode, rollback.output)
    end

    readPrevious(app)
  end

  if schedule then
    app.savingSchedule = nil

    if schedule.exitCode ~= 0 then
      noctalia.log(`vanilla-os: the schedule was not saved ({schedule.exitCode})`)
      tellFailure("notify.schedule_failed", schedule.exitCode, schedule.output)
    end
  end
end

-- An update that VSO started leaves no result here. One that was installing and is gone without
-- having finished has failed.
local function noticeLostUpdate(app: App, before: files.Files)
  local hasEnded = before.isRunning and not app.files.isRunning

  if hasEnded and before.isFinalizing and app.files.finishedAt == nil and not app.isUpdating then
    fail(app, nil)
  end
end

-- The lock has the start of an update, and is gone when it ends.
local function rememberStart(app: App)
  local current = app.files
  local startedAt = if current.isRunning
    then current.startedAt
    elseif current.finishedAt then app.memory.startedAt
    else nil

  if startedAt ~= app.memory.startedAt then
    app.memory.startedAt = startedAt
    store.save(app.memory)
  end
end

function M.tick(app: App)
  local before = app.files
  app.files = files.read()
  rememberStart(app)
  noticeLostUpdate(app, before)
  takeResults(app)

  if app.files.finishedAt then
    app.failure = nil
    notices.ready(app.memory, app.files.finishedAt)
  end

  M.publish(app)
end

function M.checkWhenDue(app: App)
  local hours = tonumber(noctalia.getConfig("check_hours")) or 0
  local age = noctalia.nowMs() - (app.memory.checkedAt or 0)

  if hours > 0 and age >= hours * HOUR_MS and noctalia.nowMs() >= app.nextCheckAt then
    M.check(app)
  end
end

return table.freeze(M)
