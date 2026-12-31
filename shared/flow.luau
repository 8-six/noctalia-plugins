--!strict
-- Work that waits, written from top to bottom: each piece runs in a coroutine, and every function here that waits lets
-- the others go on.

local clock = require("./clock.luau")

-- Whoever waits for something to happen. One event may stand for many things: those who wait look again.
export type Event = { waiting: { (isFired: boolean) -> () } }

local M = {}

local function resume(running: thread, ...: any)
  local isFine, problem = coroutine.resume(running, ...)

  if not isFine then
    local plugin = string.match(noctalia.pluginDir() or "", "[^/]+$") or "plugin"
    noctalia.log(`[{plugin}] error: {problem}\n{debug.traceback(running)}`)
  end
end

function M.run(work: () -> ())
  resume(coroutine.create(work))
end

-- Waits for `begin` to call back, and returns what it was given.
function M.await(begin: (onDone: (...any) -> ()) -> ()): ...any
  local running = coroutine.running()
  local answer: { [any]: any }? = nil
  local isWaiting = false

  begin(function(...)
    answer = table.pack(...)

    if isWaiting then
      isWaiting = false
      resume(running)
    end
  end)

  if answer == nil then
    isWaiting = true
    coroutine.yield()
  end

  local found = answer :: { [any]: any }

  return table.unpack(found :: any, 1, found.n)
end

function M.sleep(ms: number)
  M.await(function(onDone)
    clock.after(ms, onDone)
  end)
end

function M.event(): Event
  return { waiting = {} }
end

function M.fire(event: Event)
  local waiting = event.waiting
  event.waiting = {}

  for _, onDone in waiting do
    onDone(true)
  end
end

-- False when the time was over first. Without a time it waits for as long as it takes.
function M.wait(event: Event, ms: number?): boolean
  return M.await(function(onDone)
    local timer: clock.Timer? = nil

    local function onFired(isFired: boolean)
      if timer then
        clock.cancel(timer)
      end

      onDone(isFired)
    end

    if ms then
      timer = clock.after(ms, function()
        table.remove(event.waiting, table.find(event.waiting, onFired) or #event.waiting + 1)
        onDone(false)
      end)
    end

    table.insert(event.waiting, onFired)
  end)
end

-- Waits until the condition is met, and says whether that was in time.
function M.till(event: Event, isMet: () -> boolean, ms: number): boolean
  local deadline = noctalia.nowMs() + ms

  while not isMet() do
    local left = deadline - noctalia.nowMs()

    if left <= 0 or not M.wait(event, left) then
      return isMet()
    end
  end

  return true
end

return table.freeze(M)
