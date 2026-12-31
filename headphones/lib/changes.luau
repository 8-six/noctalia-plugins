--!strict
-- The settings on their way to the headphones. They go one at a time, and the panel already shows them.

local headset = require("./headset.luau")

export type KeyFunction = { slot: string, ["function"]: string }
export type Change = { key: string, value: any, isSent: boolean? }

-- The headphones have one or the other.
local OPPOSITES: { [string]: string? } = { ldac = "two_devices", two_devices = "ldac" }

local M = {}

local function isSame(a: Change, b: Change): boolean
  return a.key == b.key and (a.key ~= "key" or a.value.slot == b.value.slot)
end

-- Takes the place of an earlier value that has not been sent.
function M.add(list: { Change }, change: Change)
  for i, waiting in list do
    if not waiting.isSent and isSame(waiting, change) then
      list[i] = change

      return
    end
  end

  table.insert(list, change)
end

function M.remove(list: { Change }, change: Change)
  local position = table.find(list, change)

  if position then
    table.remove(list, position)
  end
end

local function with(state: headset.State, key: string, value: any): headset.State
  local changed: any = table.clone(state)

  if key == "key" then
    changed.keys = table.clone(state.keys)
    changed.keys[value.slot] = value["function"]
  elseif key == "timer" then
    changed.timer = { minutes = value, left = value }
  else
    changed[key] = value
  end

  local opposite = OPPOSITES[key]

  if opposite and value == true and changed[opposite] ~= nil then
    changed[opposite] = false
  end

  return changed
end

-- The headphones as they will be.
function M.applied(list: { Change }, state: headset.State): headset.State
  for _, change in list do
    state = with(state, change.key, change.value)
  end

  return state
end

return table.freeze(M)
