--!strict
-- A program that stays and takes input. The host gives a stream no way to write to it, so its input is a pipe with a
-- name, which is gone from the disk before anything is written: only this process reaches it, through /proc.

local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local log = require("../lib/log.luau")

export type Program = { pid: string?, isOpen: boolean }

local START_MS, WRITE_MS = 3000, 3000
local OWN = [[^pid |^\{"exit"]]
local PID, EXIT = "^pid (%d+)$", '^{"exit":(%d+)}$'

-- The pipe is open for reading and writing, so it never ends by itself.
local START = [[f=$(mktemp -u "${XDG_RUNTIME_DIR:-/tmp}/headphones.XXXXXX") && mkfifo -m 600 "$f" || exit
exec 3<>"$f"; rm "$f"
{ %s <&3 2>&1 3>&- &
echo "pid $!"; wait $!; printf '\n{"exit":%%d}\n' $?; }]]
local WRITE = [[printf "$2" >"/proc/$1/fd/0"]]

local M = {}

-- Waits until the program runs. nil when it does not. `onLine` gets the lines that match a pattern, and
-- `event` fires when it ends.
function M.start(event: flow.Event, command: { string }, pattern: string, onLine: (string) -> ()): Program?
  local self: Program = { pid = nil, isOpen = true }

  local script = commands.filter(string.format(START, commands.words(command)), `{OWN}|{pattern}`)

  local isAccepted = noctalia.runStream(script, function(line)
    if self.pid == nil and string.find(line, PID) then
      self.pid = string.match(line, PID)
      flow.fire(event)
    elseif string.find(line, EXIT) then
      self.isOpen = false
      flow.fire(event)
    else
      onLine(line)
    end
  end)

  if not isAccepted then
    return nil
  end

  flow.till(event, function()
    return self.pid ~= nil or not self.isOpen
  end, START_MS)

  return if self.pid then self else nil
end

local function octal(data: string): string
  return (string.gsub(data, ".", function(octet)
    return string.format("\\%03o", string.byte(octet))
  end))
end

-- Waits until the program can read it.
function M.write(self: Program, data: string): boolean
  local pid = self.pid

  if pid == nil or not self.isOpen then
    return false
  end

  return flow.await(function(onDone)
    local command = { "sh", "-c", WRITE, "sh", pid, octal(data) }
    local isAccepted = noctalia.runAsync(command, function(result)
      onDone(result.exitCode == 0 and not result.timedOut)
    end, WRITE_MS)

    if not isAccepted then
      onDone(false)
    end
  end)
end

-- Its shell waits for it, so the number is still of this program while it is open.
function M.stop(self: Program)
  if self.isOpen and self.pid then
    noctalia.runAsync({ "sh", "-c", 'kill "$1"', "sh", self.pid }, function(result)
      if result.exitCode ~= 0 then
        log.info("a program had already ended")
      end
    end)
  end
end

return table.freeze(M)
