--!strict
-- The notification of a low battery, once each time it runs down.

local battery = require("../lib/battery.luau")
local headset = require("../lib/headset.luau")

export type Said = { [string]: boolean? } -- by address

local M = {}

function M.check(said: Said, headsets: { headset.Headset })
  local limit = tonumber(noctalia.getConfig("low_battery")) or 0

  for _, current in headsets do
    local lowest, side = battery.lowest(current.state.battery)

    if lowest and headset.isHere(current) then
      local isDue, wasSaid = battery.alert(lowest, limit, said[current.address] == true)
      said[current.address] = wasSaid

      if isDue then
        local _, model = headset.brandAndModel(current.name)
        noctalia.notify(
          noctalia.tr("notify.low", { name = model }),
          noctalia.tr(`notify.low_detail.{side or "main"}`, { level = lowest.level })
        )
      end
    end
  end
end

return table.freeze(M)
