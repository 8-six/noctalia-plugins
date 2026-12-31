--!strict
-- Programs, for work that runs in a coroutine: it waits for them, and what fails ends the work with a problem.

local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local room = require("../lib/room.luau")

-- What a piece of work tells while it runs.
export type Task = {
  step: (step: room.Step) -> (),
  line: (line: string) -> (),
}

local QUICK_MS = 15000
local NOT_FOUND = 127
local CANCELLED = "cancelled"

-- The host does not say that a stream ended, or with what. The numbers come in lines of their own.
local STREAM = [[{ %s </dev/null & echo "neko-pid $!"; wait $!; printf '\nneko-exit %%d\n' $?; } 2>&1]]
local PID, EXIT = "^neko%-pid (%d+)$", "^neko%-exit (%d+)$"

-- Docker writes these for each layer. All at once, they could fill the queue of the host.
local NOISE = ": (Pulling fs layer|Waiting|Already exists|Verifying Checksum)$"

local pid: string? = nil
local isCancelled = false

local M = {}

function M.fail(cause: room.Cause, line: string?): never
  error({ cause = cause, line = line or "" }, 0)
end

-- What `fail` raised, or nil when the user cancelled. Anything else is a mistake of the plugin.
function M.problemOf(raised: any): room.Problem?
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

-- What the program prints. Fails when it does.
function M.output(command: { string }, cause: room.Cause, ms: number?): string
  local result = M.run(command, ms)

  if result.timedOut then
    M.fail(cause, `{command[1]} {command[2]}: timeout`)
  elseif result.exitCode ~= 0 then
    M.fail(cause, M.lastLine(result.stderr))
  end

  return result.stdout
end

-- For what takes longer than the minute that `run` has. Returns the exit code, and the last line.
function M.follow(task: Task, command: { string }): (number, string)
  local script = `{string.format(STREAM, commands.words(command))} | grep --line-buffered -vE {commands.quote(NOISE)}`
  local last = ""

  local code = flow.await(function(onDone)
    local isAccepted = noctalia.runStream(script, function(line)
      local started, ended = string.match(line, PID), string.match(line, EXIT)

      if started then
        pid = started
      elseif ended then
        onDone(tonumber(ended))
      elseif string.find(line, "%S") then
        last = line
        task.line(line)
      end
    end)

    if not isAccepted then
      onDone(NOT_FOUND)
    end
  end)

  pid = nil

  if isCancelled then
    isCancelled = false
    error(CANCELLED, 0)
  end

  return code, last
end

-- Ends what `follow` waits for.
function M.cancel()
  if pid then
    isCancelled = true
    noctalia.runAsync({ "kill", pid })
  end
end

return table.freeze(M)
