--!strict
-- Headphones for the tests, as headphonesd describes them.

local headset = require("../lib/headset.luau")

local M = {}

function M.headset(address: string, status: headset.Status, state: any?): headset.Headset
  local full = { battery = {}, keys = {} }

  for name, value in (state or {}) :: { [string]: any } do
    (full :: any)[name] = value
  end

  return {
    address = address,
    name = "QCY H3 Pro",
    status = status,
    connected = status ~= "away" and status ~= "restarting",
    features = {
      scenes = { adaptive = 0, travel = 3 },
      equalizer = { limit = 8, frequencies = { 32, 64, 1000 }, presets = { "default" } },
      keys = {},
      functions = {},
    },
    restarts = { "ldac" },
    state = full :: any,
  }
end

return table.freeze(M)
