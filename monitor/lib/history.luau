--!strict
-- The last samples of what has a graph, and how they become points between 0 and 1.

local sample = require("./sample.luau")

export type History = { processor: { number }, received: { number }, sent: { number } }

local POINTS = 120
local SMALLEST_SCALE = 64 * 1024 -- bytes per second: a quiet network stays a flat line
local HEADROOM = 1.05

local M = {}

function M.new(): History
  return { processor = {}, received = {}, sent = {} }
end

local function push(values: { number }, value: number)
  table.insert(values, value)

  if #values > POINTS then
    table.remove(values, 1)
  end
end

function M.add(history: History, current: sample.Sample)
  push(history.processor, current.processor.use)
  push(history.received, current.network.received)
  push(history.sent, current.network.sent)
end

-- The values as parts of `scale`. A short history starts at the right, after zeros.
function M.points(values: { number }, scale: number): { number }
  local points: { number } = {}
  local missing = POINTS - #values

  for i = 1, POINTS do
    points[i] = if i <= missing then 0 else math.clamp(values[i - missing] / scale, 0, 1)
  end

  return points
end

-- For a graph that is turned upside down.
function M.reversed(points: { number }): { number }
  local reversed: { number } = {}

  for i = #points, 1, -1 do
    table.insert(reversed, points[i])
  end

  return reversed
end

-- One scale for both directions: a power of two above the highest value, so that it seldom changes.
function M.networkScale(history: History): number
  local highest = 0

  for _, values in { history.received, history.sent } do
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
