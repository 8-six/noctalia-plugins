--!strict
-- The settings on their way to the headphones. They go one at a time, and the panel already shows them.

local headset = require("./headset.luau")

type Headset = headset.Headset

export type KeyFunction = { slot: string, ["function"]: string }

export type Change = {
  address: string,
  key: string,
  value: any,
  isSent: boolean?,
  isDone: boolean?, -- and waits for the headphones to say the same
}

-- The headphones have one or the other.
local OPPOSITES: { [string]: string? } = { ldac = "two_devices", two_devices = "ldac" }

local M = {}

local function isSame(a: Change, b: Change): boolean
  return a.address == b.address and a.key == b.key and (a.key ~= "key" or a.value.slot == b.value.slot)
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

-- The one to send now. nil while another is on its way.
function M.next(list: { Change }): Change?
  for _, change in list do
    if not change.isDone then
      return if change.isSent then nil else change
    end
  end

  return nil
end

function M.remove(list: { Change }, change: Change)
  local position = table.find(list, change)

  if position then
    table.remove(list, position)
  end
end

function M.removeDone(list: { Change }): boolean
  local count = #list

  for i = count, 1, -1 do
    if list[i].isDone then
      table.remove(list, i)
    end
  end

  return #list < count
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
function M.applied(list: { Change }, headsets: { Headset }): { Headset }
  local shown: { Headset } = table.clone(headsets)

  for i, current in headsets do
    for _, change in list do
      -- Without the controls there is no state to change.
      if change.address == current.address and current.status == "ready" then
        shown[i] = table.clone(shown[i])
        shown[i].state = with(shown[i].state, change.key, change.value)
      end
    end
  end

  return shown
end

return table.freeze(M)
