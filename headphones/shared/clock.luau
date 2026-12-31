--!strict
-- Timers over the one tick that the host gives. With nothing to wait for, the service sleeps.

export type Timer = { due: number, run: () -> () }

local SOONEST, IDLE = 16, 3600000 -- ms

local timers: { Timer } = {}
local interval = 0

local M = {}

local function follow()
  local now = noctalia.nowMs()
  local wanted = IDLE

  for _, timer in timers do
    wanted = math.min(wanted, math.max(SOONEST, timer.due - now))
  end

  if wanted ~= interval then
    interval = wanted
    noctalia.setUpdateInterval(wanted)
  end
end

function M.after(ms: number, run: () -> ()): Timer
  local timer = { due = noctalia.nowMs() + ms, run = run }
  table.insert(timers, timer)
  follow()

  return timer
end

function M.cancel(timer: Timer)
  local position = table.find(timers, timer)

  if position then
    table.remove(timers, position)
  end
end

-- From `update`.
function M.tick()
  local now = noctalia.nowMs()
  local due: { Timer } = {}

  for i = #timers, 1, -1 do
    if timers[i].due <= now then
      table.insert(due, table.remove(timers, i) :: Timer)
    end
  end

  for i = #due, 1, -1 do
    due[i].run()
  end

  follow()
end

return table.freeze(M)
