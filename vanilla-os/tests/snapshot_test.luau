--!strict

local testing = require("../../.tools/testing.luau")

local snapshot = require("../lib/snapshot.luau")

local IDLE: snapshot.Signals = {
  isSupported = true,
  isSwitching = false,
  isRunning = false,
  isFinalizing = false,
  hasFinished = false,
  isStopRequested = false,
  isPrevious = false,
  hasFailed = false,
  hasUpdate = false,
}

local function phaseWith(changes: { [string]: boolean }): snapshot.Phase
  local signals: { [string]: boolean? } = table.clone(IDLE) :: any

  for name, value in changes do
    signals[name] = value
  end

  return snapshot.phase(signals :: any)
end

local function check(name: string, changes: { [string]: boolean }, want: snapshot.Phase)
  testing.check(name, phaseWith(changes), want)
end

check("nothing to do", {}, "current")
check("an update waits", { hasUpdate = true }, "available")
check("a computer without ABRoot", { isSupported = false, hasUpdate = true }, "unsupported")
check("an update runs", { isRunning = true, hasUpdate = true }, "downloading")
check("a cancelled update stops", { isRunning = true, isStopRequested = true }, "stopping")
check(
  "installing goes on after a cancel",
  { isRunning = true, isStopRequested = true, isFinalizing = true },
  "installing"
)
check("installed, before the restart", { hasFinished = true, hasUpdate = true }, "ready")
check("the block after a cancel is not a running update", { isStopRequested = true, hasUpdate = true }, "available")
check("a failure is shown before the update it was about", { hasFailed = true, hasUpdate = true }, "failed")
check("the previous version comes before an update", { isPrevious = true, hasUpdate = true }, "previous")
check("keeping a version holds the lock of an update", { isSwitching = true, isRunning = true }, "switching")

testing.finish()
