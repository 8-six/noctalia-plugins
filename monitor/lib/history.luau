--!strict
-- The last samples of what has a graph, and how they become points between 0 and 1.

local memory = require("./memory.luau")
local sample = require("./sample.luau")

export type History = {
  processor: { number },
  memory: { number },
  graphics: { number },
  received: { number },
  sent: { number },
  read: { number },
  written: { number },
}

local POINTS = 120
local SMALLEST_SCALE = 64 * 1024 -- bytes per second: a quiet network stays a flat line
local HEADROOM = 1.05

local M = {}

function M.new(): History
  return { processor = {}, memory = {}, graphics = {}, received = {}, sent = {}, read = {}, written = {} }
end

-- Keeps the last ones only.
function M.push(values: { number }, value: number)
  table.insert(values, value)

  if #values > POINTS then
    table.remove(values, 1)
  end
end

function M.add(history: History, current: sample.Sample)
  M.push(history.processor, current.processor.use)
  M.push(history.memory, memory.share(current.memory.usedBytes, current.memory.totalBytes))
  M.push(history.graphics, if current.graphics then current.graphics.use or 0 else 0)
  M.push(history.received, current.network.received)
  M.push(history.sent, current.network.sent)
  M.push(history.read, current.disks.read)
  M.push(history.written, current.disks.written)
end

-- The values as parts of `scale`. A short history starts at the right, after zeros.
function M.points(values: { number }, scale: number): { number }
  local points: { number } = table.create(POINTS, 0)
  local missing = POINTS - #values

  for i = 1, POINTS do
    points[i] = if i <= missing then 0 else math.clamp(values[i - missing] / scale, 0, 1)
  end

  return points
end

-- For a graph that is turned upside down.
function M.reversed(points: { number }): { number }
  local count = #points
  local reversed: { number } = table.create(count, 0)

  for i, point in points do
    reversed[count - i + 1] = point
  end

  return reversed
end

-- One scale for both directions: a power of two above the highest value, so that it seldom changes.
function M.scale(one: { number }, other: { number }): number
  local highest = 0

  for _, values in { one, other } do
    for _, value in values do
      highest = math.max(highest, value)
    end
  end

  local scale = SMALLEST_SCALE

  while scale < highest * HEADROOM do
    scale *= 2
  end

  return scale
end

return table.freeze(M)
