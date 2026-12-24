--!strict
-- Two movements: a change of the main card, which slides in, and the bar that runs while there is no
-- progress to show.

local style = require("../ui/style.luau")
local tokens = require("../lib/tokens.luau")

export type Motion = {
  shown: string?,
  shownAt: number,
  elapsedMs: number,
  sweepMs: number,
  rows: number?,
  rowsAt: number,
}

local SWEEP_MS = 4 * tokens.ANIMATION_MS.slow
local DOUBLE_CLICK_MS = 400
local ROWS_MS = 800 -- time to see that another row is there now
local FIRST_OPACITY = 0.35 -- an empty card would flash
local MAX_FRAME_MS = 64 -- a long frame is a pause, not a jump

local M = {}

function M.new(): Motion
  return { shown = nil, shownAt = 0, elapsedMs = 0, sweepMs = 0, rows = nil, rowsAt = 0 }
end

-- Starts the slide when `content` is not what the card showed. The first content is there at once.
function M.show(motion: Motion, content: string)
  if motion.shown ~= content then
    motion.elapsedMs = if motion.shown == nil then tokens.ANIMATION_MS.normal else 0
    motion.shownAt = if motion.shown == nil then 0 else noctalia.nowMs()
    motion.shown = content
  end
end

-- False right after a change, when the second half of a double click would press a button that was not
-- there for the first.
function M.takesClicks(motion: Motion): boolean
  return noctalia.nowMs() - motion.shownAt >= DOUBLE_CLICK_MS
end

-- The same for a list, whose rows move up when one goes.
function M.showRows(motion: Motion, count: number)
  if motion.rows ~= count then
    motion.rowsAt = if motion.rows == nil then 0 else noctalia.nowMs()
    motion.rows = count
  end
end

function M.takesRowClicks(motion: Motion): boolean
  return noctalia.nowMs() - motion.rowsAt >= ROWS_MS
end

function M.tick(motion: Motion, deltaMs: number)
  local step = math.min(deltaMs, MAX_FRAME_MS) * style.motionSpeed()
  motion.elapsedMs += step
  motion.sweepMs = (motion.sweepMs + step) % SWEEP_MS
end

function M.isSliding(motion: Motion): boolean
  return style.motionSpeed() > 0 and motion.elapsedMs < tokens.ANIMATION_MS.normal
end

-- From 0 to 1, fast first.
function M.entrance(motion: Motion): number
  if not M.isSliding(motion) then
    return 1
  end

  return 1 - (1 - motion.elapsedMs / tokens.ANIMATION_MS.normal) ^ 3
end

-- One turn, from 0 to 1, at an even speed.
function M.turn(motion: Motion): number
  return motion.sweepMs / SWEEP_MS
end

function M.opacity(entrance: number): number
  return FIRST_OPACITY + (1 - FIRST_OPACITY) * entrance
end

-- Where the running bar is, from 0 to 1, at one speed: it is out of sight at both ends.
function M.sweep(motion: Motion): number
  return motion.sweepMs / SWEEP_MS
end

return table.freeze(M)
