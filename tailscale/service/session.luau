--!strict
-- What the parts of the service know together. Each may change it, and `publish` shows it to the other entries.

local keys = require("../lib/keys.luau")
local network = require("../lib/network.luau")

local M = {
  current = network.empty("starting"),
  isPanelOpen = false,
}

function M.publish()
  noctalia.state.set(keys.NETWORK, M.current)
end

return M
