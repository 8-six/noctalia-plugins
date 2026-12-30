--!strict
-- The files ABRoot and VSO keep, all readable without root.

local abroot = require("../lib/abroot.luau")

export type Files = {
  isRunning: boolean,
  startedAt: number?, -- seconds; nil when nothing runs
  isFinalizing: boolean,
  isStopRequested: boolean,
  finishedAt: number?, -- seconds; nil when no installed version waits for a restart
}

local LOCK = "/run/abroot/operation.lock"
local FINALIZING = "/run/abroot/finalizing"
local FINISHED = "/run/abroot/finished"
local STOP = "/run/abroot/userStop"
local CONFIG = "/etc/vso/config.json"

local M = {}

local readAt: number? = nil -- the time of the file that `schedule` is of
local schedule: string? = nil

-- `abroot rollback` can leave its lock behind, so a lock counts only while its process lives.
local function isLocked(): boolean
  if not noctalia.fileExists(LOCK) then
    return false
  end

  local pid = string.match(noctalia.readFile(LOCK) or "", "%d+")

  return pid == nil or noctalia.fileExists(`/proc/{pid}`)
end

function M.read(): Files
  local isRunning = isLocked()
  local lock = if isRunning then noctalia.fileInfo(LOCK) else nil
  local finished = if noctalia.fileExists(FINISHED) then noctalia.fileInfo(FINISHED) else nil

  return {
    isRunning = isRunning,
    startedAt = if lock then lock.mtime else nil,
    isFinalizing = isRunning and noctalia.fileExists(FINALIZING),
    isStopRequested = noctalia.fileExists(STOP),
    finishedAt = if finished then finished.mtime else nil,
  }
end

function M.kernel(): string
  return noctalia.string.trim(noctalia.readFile("/proc/sys/kernel/osrelease") or "")
end

-- Asked every second, so the file is read only after a change.
function M.schedule(): string?
  local info = if noctalia.fileExists(CONFIG) then noctalia.fileInfo(CONFIG) else nil
  local changedAt = if info then info.mtime else nil

  if changedAt ~= readAt then
    local content = if info then noctalia.readFile(CONFIG) else nil
    schedule = if content then abroot.schedule(noctalia.json.decode(content)) else nil
    readAt = changedAt
  end

  return schedule
end

return table.freeze(M)
