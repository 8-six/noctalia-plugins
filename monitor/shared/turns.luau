--!strict
-- Work that does not fit in one callback, which the host ends after 25 ms: a service does it in turns of a few
-- milliseconds, one per update, and asks for quick updates until nothing is left. A job that walks over a lot of data
-- calls `breathe` on the way, and goes on in the next turn from there.

-- Each call does a little and says whether there is more. An error in it ends only that job.
export type Work = () -> ...boolean
export type OnError = (message: string) -> ()

type Job = { thread: thread, onError: OnError? }

export type Turns = {
  jobs: { Job }, -- the next one first
  restMs: number, -- between two updates without work
  isQuick: boolean,
}

local QUICK_MS = 16
local TURN_SECONDS = 0.008 -- nothing starts after that, which leaves the rest of the 25 ms to what had started

local endsAt = math.huge -- of the current turn

local M = {}

function M.new(restMs: number): Turns
  return { jobs = {}, restMs = restMs, isQuick = false }
end

local function hurry(self: Turns, isQuick: boolean)
  if self.isQuick ~= isQuick then
    self.isQuick = isQuick
    noctalia.setUpdateInterval(if isQuick then QUICK_MS else self.restMs)
  end
end

function M.rest(self: Turns, restMs: number)
  self.restMs = restMs

  if not self.isQuick then
    noctalia.setUpdateInterval(restMs)
  end
end

-- Waits for the next turn when this one is over. Outside a job there are no turns, and it does nothing.
function M.breathe()
  if os.clock() >= endsAt and coroutine.isyieldable() then
    coroutine.yield()
  end
end

function M.add(self: Turns, work: Work, onError: OnError?)
  local thread = coroutine.create(function()
    while work() do
      M.breathe()
    end
  end)
  table.insert(self.jobs, { thread = thread, onError = onError })
  hurry(self, true)
end

-- Call it first in `update`. It says whether it did something, so that the usual work can wait for a quiet update.
function M.run(self: Turns): boolean
  local hasWorked = false
  endsAt = os.clock() + TURN_SECONDS

  while self.jobs[1] and os.clock() < endsAt do
    local job = self.jobs[1]
    local isFine, message = coroutine.resume(job.thread)
    hasWorked = true

    if coroutine.status(job.thread) ~= "dead" then
      break -- it used the whole turn
    end

    table.remove(self.jobs, 1)

    if not isFine then
      noctalia.log(`a job failed: {message}`)

      if job.onError then
        job.onError(tostring(message))
      end
    end
  end

  endsAt = math.huge

  if #self.jobs == 0 then
    hurry(self, false)
  end

  return hasWorked
end

return table.freeze(M)
