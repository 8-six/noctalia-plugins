--!strict
-- Work that does not fit in one callback, which the host ends after 25 ms: a service does it in turns of a few
-- milliseconds, one per update, and asks for quick updates until nothing is left.

-- Each call does a little and says whether there is more. An error in it ends only that job.
export type Work = () -> ...boolean
export type OnError = (message: string) -> ()

type Job = { work: Work, onError: OnError? }

export type Turns = {
  jobs: { Job }, -- the next one first
  restMs: number, -- between two updates without work
  isQuick: boolean,
}

local QUICK_MS = 16
local TURN_SECONDS = 0.008 -- no job starts after that, which leaves the rest of the 25 ms to the last one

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

function M.add(self: Turns, work: Work, onError: OnError?)
  table.insert(self.jobs, { work = work, onError = onError })
  hurry(self, true)
end

-- Call it first in `update`. It says whether it did something, so that the usual work can wait for a quiet update.
function M.run(self: Turns): boolean
  local startedAt = os.clock()
  local hasWorked = false

  while self.jobs[1] and os.clock() - startedAt < TURN_SECONDS do
    local job = self.jobs[1]
    local isDone, hasMore = pcall(job.work)
    hasWorked = true

    if isDone and hasMore then
      continue
    end

    table.remove(self.jobs, 1)

    if not isDone then
      noctalia.log(`a job failed: {hasMore}`)

      if job.onError then
        job.onError(tostring(hasMore))
      end
    end
  end

  if #self.jobs == 0 then
    hurry(self, false)
  end

  return hasWorked
end

return table.freeze(M)
