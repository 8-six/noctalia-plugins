--!strict
-- The count both entries share. Entries run in separate Luau VMs and meet in noctalia.state.

local KEY = "counter"

local M = { KEY = KEY }

function M.parse(value: any): number
  return if type(value) == "number" and value > 0 then math.floor(value) else 0
end

function M.read(): number
  return M.parse(noctalia.state.get(KEY))
end

function M.add(amount: number)
  noctalia.state.set(KEY, M.read() + amount)
end

return table.freeze(M)
