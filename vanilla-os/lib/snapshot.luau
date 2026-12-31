--!strict
-- What the service publishes about the system, and how ABRoot's files add up to one phase.

local problem = require("./problem.luau")

export type Phase =
  "unsupported"
  | "unknown" -- not checked yet
  | "current"
  | "available"
  | "downloading"
  | "installing"
  | "stopping"
  | "ready"
  | "failed"
  | "previous" -- the computer was started into the version before the current one
  | "switching" -- `abroot rollback` makes that version the one that starts

export type Version = { root: string, digest: string, installedAt: number? }

export type System = {
  kernel: string,
  arguments: string,
  added: { string }, -- packages, like the next two
  removed: { string },
  pending: { string }, -- changes that wait for the next update
}

export type Snapshot = {
  phase: Phase,
  isChecking: boolean,
  isRestarting: boolean, -- asked for, and the session is about to end
  isBlocked: boolean, -- a cancelled update blocks every other one until a restart or `--unblock`
  checkedAt: number?, -- milliseconds
  startedAt: number?, -- milliseconds; only while an update runs
  tookMs: number?, -- only when it is installed
  problem: problem.Problem?, -- of the last update
  checkProblem: problem.Problem?, -- of the last check
  last: Failure?, -- also after a check that went well
  version: Version?,
  system: System?,
  schedule: string?,
  isSavingSchedule: boolean,
}

export type Failure = { problem: problem.Problem, at: number } -- milliseconds

export type Signals = {
  isSupported: boolean,
  isSwitching: boolean,
  isRunning: boolean,
  isFinalizing: boolean,
  hasFinished: boolean,
  isStopRequested: boolean,
  isPrevious: boolean,
  hasFailed: boolean,
  hasUpdate: boolean?, -- nil when nobody has checked
}

local M = {}

local function runningPhase(signals: Signals): Phase
  if signals.isFinalizing then
    return "installing"
  end

  return if signals.isStopRequested then "stopping" else "downloading"
end

function M.phase(signals: Signals): Phase
  if not signals.isSupported then
    return "unsupported"
  elseif signals.isSwitching then
    return "switching"
  elseif signals.isRunning then
    return runningPhase(signals)
  elseif signals.hasFinished then
    return "ready"
  elseif signals.isPrevious then
    return "previous"
  elseif signals.hasFailed then
    return "failed"
  elseif signals.hasUpdate == nil then
    return "unknown"
  end

  return if signals.hasUpdate then "available" else "current"
end

function M.isBusy(phase: Phase): boolean
  return phase == "downloading" or phase == "installing" or phase == "stopping" or phase == "switching"
end

function M.otherRoot(version: Version): string
  return if version.root == "A" then "B" else "A"
end

return table.freeze(M)
