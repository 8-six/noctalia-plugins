--!strict
-- Programs, for work that runs in a coroutine: it waits for them, and what fails ends the work with a problem.

local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local sessions = require("../lib/session.luau")

-- A program that takes long, to cancel it. One at a time.
export type Job = { pid: string?, isCancelled: boolean }

local QUICK_MS = 15000
local NOT_FOUND = 127
local CANCELLED = "cancelled"

-- The host does not say that a stream ended, or with what. The numbers come in lines of their own.
local STREAM = [[{ %s </dev/null & echo "devtools-pid $!"; wait $!; printf '\ndevtools-exit %%d\n' $?; } 2>&1]]
local PID, EXIT = "^devtools%-pid (%d+)$", "^devtools%-exit (%d+)$"

local M = {}

function M.fail(cause: sessions.Cause, line: string?, tool: string?): never
  error({ cause = cause, line = line or "", tool = tool }, 0)
end

-- What `fail` raised, or nil when the user cancelled. Anything else is a mistake of the plugin.
function M.problemOf(raised: any): sessions.Problem?
  if raised == CANCELLED then
    return nil
  elseif type(raised) == "table" and raised.cause then
    return raised
  end

  return { cause = "unknown", line = tostring(raised) }
end

-- The line that tells the most: programs end with it.
function M.lastLine(output: string): string
  return string.match(noctalia.string.trim(output), "([^\n]*)$") or ""
end

function M.run(command: { string }, ms: number?): CommandResult
  return flow.await(function(onDone)
    if not noctalia.runAsync(command, onDone, ms or QUICK_MS) then
      onDone({ exitCode = NOT_FOUND, stdout = "", stderr = `{command[1]} did not start`, timedOut = false })
    end
  end)
end

function M.job(): Job
  return { pid = nil, isCancelled = false }
end

-- For what takes longer than the minute that `run` has. Returns the exit code, and the last line.
function M.follow(job: Job, command: { string }, onLine: (string) -> ()): (number, string)
  local last = ""
  job.isCancelled = false

  local code = flow.await(function(onDone)
    local isAccepted = noctalia.runStream(string.format(STREAM, commands.words(command)), function(line)
      local started, ended = string.match(line, PID), string.match(line, EXIT)

      if started then
        job.pid = started
      elseif ended then
        onDone(tonumber(ended))
      elseif string.find(line, "%S") then
        last = line
        onLine(line)
      end
    end)

    if not isAccepted then
      onDone(NOT_FOUND)
    end
  end)

  job.pid = nil

  if job.isCancelled then
    error(CANCELLED, 0)
  end

  return code, last
end

-- Ends what `follow` waits for.
function M.cancel(job: Job)
  if job.pid then
    job.isCancelled = true
    noctalia.runAsync({ "kill", job.pid })
  end
end

return table.freeze(M)
