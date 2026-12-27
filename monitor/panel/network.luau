--!strict
-- The card of the network: what arrives above the line and what leaves below it, on one scale.

local chart = require("../ui/chart.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local rate = require("./rate.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")

local RECEIVED_PART = 0.6 -- of the height, since more arrives than leaves

local M = {}

-- `height` is of the graphs.
function M.draw(network: sample.Network, history: histories.History, width: number, height: number): UiNode
  return style.card({ key = "network", width = width }, {
    title.draw(noctalia.tr("network"), { rate.draw("received", network.received), rate.draw("sent", network.sent) }),
    chart.mirrored(layout.inside(width), height, history.received, history.sent, RECEIVED_PART),
  })
end

return table.freeze(M)
