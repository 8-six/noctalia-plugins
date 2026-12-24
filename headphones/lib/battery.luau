--!strict
-- Which battery matters, and when it is worth a notification.

local headset = require("./headset.luau")

type Batteries = { [string]: headset.Battery? }

local SIDES = { "main", "left", "right", "case" }
local CASE = "case"
local REARM = 5 -- above the limit, so that a level that wavers does not notify twice

local M = { SIDES = SIDES }

-- The emptiest side. The case does not play, so it does not count.
function M.lowest(batteries: Batteries): (headset.Battery?, string?)
  local lowest: headset.Battery? = nil
  local where: string? = nil

  for _, side in SIDES do
    local battery = batteries[side]

    if side ~= CASE and battery and (lowest == nil or battery.level < lowest.level) then
      lowest, where = battery, side
    end
  end

  return lowest, where
end

function M.isLow(battery: headset.Battery, limit: number): boolean
  return battery.level <= limit and not battery.charging
end

-- Whether to say now that it is low, and whether it has been said after this. A limit of 0 never says it.
function M.alert(battery: headset.Battery, limit: number, wasSaid: boolean): (boolean, boolean)
  if limit > 0 and M.isLow(battery, limit) then
    return not wasSaid, true
  end

  return false, wasSaid and battery.level <= limit + REARM and not battery.charging
end

return table.freeze(M)
