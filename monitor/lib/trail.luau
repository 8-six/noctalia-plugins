--!strict
-- What each process has used since the panel opened, for the graphs of its details.

local histories = require("./history.luau")
local process = require("./process.luau")

type Process = process.Process

export type Use = { cpu: { number }, memory: { number } }
export type Trail = { [string]: Use? }

local M = {}

-- A pid is used again, so the start tells two processes apart.
local function keyOf(current: Process): string
  return `{current.pid}:{current.start}`
end

-- The trail with one more sample, and without the processes that ended.
function M.after(trail: Trail, processes: { Process }): Trail
  local alive: Trail = {}

  for _, current in processes do
    local key = keyOf(current)
    local use: Use = trail[key] or { cpu = {}, memory = {} }
    histories.push(use.cpu, current.cpu)
    histories.push(use.memory, current.memory)
    alive[key] = use
  end

  return alive
end

local function add(total: { number }, values: { number })
  local missing = #values - #total

  if missing > 0 then
    table.move(total, 1, #total, missing + 1)

    for i = 1, missing do
      total[i] = 0
    end
  end

  -- They end at the same sample.
  local offset = #total - #values

  for i, value in values do
    total[offset + i] += value
  end
end

-- The processes together.
function M.sum(trail: Trail, processes: { Process }): Use
  local total: Use = { cpu = {}, memory = {} }

  for _, current in processes do
    local use = trail[keyOf(current)]

    if use then
      add(total.cpu, use.cpu)
      add(total.memory, use.memory)
    end
  end

  return total
end

return table.freeze(M)
