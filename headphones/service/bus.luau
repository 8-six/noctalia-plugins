--!strict
-- BlueZ, through `gdbus`: a program that stays and tells every change, and one for each call.

local clock = require("../shared/clock.luau")
local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local gvariant = require("../lib/gvariant.luau")
local log = require("../lib/log.luau")
local tree = require("../lib/tree.luau")

export type Status = "starting" | "running" | "stopped"

local BLUEZ = "org.bluez"
-- The words of gdbus are translated otherwise.
local MONITOR = { "env", "LC_ALL=C.UTF-8", "gdbus", "monitor", "--system", "--dest", BLUEZ }
local OWNED, UNOWNED = `The name {BLUEZ} is owned by`, `The name {BLUEZ} does not have an owner`
-- The rest are parts that nobody asks for, such as the volume.
local KEPT = "owner|owned|InterfacesRemoved|org\\.bluez\\.(Device|GattService|GattCharacteristic|Battery)1'"
local ENDED = "ended"
local CALL_S = 10
local FIRST_RETRY_MS, LAST_RETRY_MS = 2000, 60000

local status: Status = "starting"
local known: tree.Tree = {}
local listeners: { [string]: ((value: string) -> ())? } = {}
local retryMs = FIRST_RETRY_MS
local onChange: () -> () = function() end

local M = {}

function M.status(): Status
  return status
end

function M.tree(): tree.Tree
  return known
end

-- A property of an object, or nil.
function M.get(path: string, interface: string, name: string): any
  return tree.get(known, path, interface)[name]
end

local function commandOf(path: string, method: string, arguments: { string }, seconds: number): { string }
  local command = { "gdbus", "call", "--system", "--dest", BLUEZ, "--object-path", path }
  table.move({ "--timeout", tostring(seconds), "--method", method }, 1, 4, #command + 1, command)

  return table.move(arguments, 1, #arguments, #command + 1, command)
end

-- Calls a method of BlueZ without waiting for its answer.
function M.send(path: string, method: string)
  noctalia.runAsync(commandOf(path, method, {}, CALL_S))
end

-- Calls a method of BlueZ and waits. Returns its answer, or nil and why there is none.
function M.call(path: string, method: string, arguments: { string }?, seconds: number?): (any, string?)
  local limit = seconds or CALL_S
  local command = commandOf(path, method, arguments or {}, limit)

  return flow.await(function(onDone)
    local isAccepted = noctalia.runAsync(command, function(result)
      if result.exitCode ~= 0 or result.timedOut then
        onDone(nil, `{method}: {string.match(result.stderr, "^[^\n]*") or "no answer"}`)

        return
      end

      flow.run(function()
        onDone(gvariant.parse(result.stdout, function()
          flow.sleep(0)
        end))
      end)
    end, (limit + 2) * 1000)

    if not isAccepted then
      onDone(nil, `{method}: too many programs`)
    end
  end)
end

-- Hands over the bytes that a characteristic announces. nil stops it.
function M.listen(path: string, listener: ((value: string) -> ())?)
  listeners[path] = listener
end

local function setStatus(changed: Status, objects: tree.Tree)
  status, known = changed, objects
  onChange()
end

local function load()
  local managed, problem = M.call("/", "org.freedesktop.DBus.ObjectManager.GetManagedObjects")

  if managed == nil then
    log.warn(problem or "BlueZ does not answer")
  end

  setStatus("running", tree.load(managed))
end

local function onLine(line: string)
  if string.find(line, OWNED, 1, true) == 1 then
    retryMs = FIRST_RETRY_MS
    flow.run(load)
  elseif string.find(line, UNOWNED, 1, true) == 1 then
    setStatus("stopped", {})
  else
    local isChanged, path, value = tree.feed(known, line)
    local listener = if path then listeners[path] else nil

    if listener and value then
      listener(value)
    elseif isChanged then
      onChange()
    end
  end
end

local function watch()
  local function again()
    log.warn(`gdbus ended, next try in {retryMs // 1000} s`)
    clock.after(retryMs, watch)
    retryMs = math.min(2 * retryMs, LAST_RETRY_MS)
    setStatus("stopped", {})
  end

  local script = `{commands.filter(`{commands.words(MONITOR)} 2>&1`, KEPT)}; echo {ENDED}`

  local isAccepted = noctalia.runStream(script, function(line)
    if line == ENDED then
      again()
    else
      onLine(line)
    end
  end)

  if not isAccepted then
    again()
  end
end

-- `listener` runs after every change of the objects.
function M.start(listener: () -> ())
  onChange = listener
  watch()
end

return table.freeze(M)
