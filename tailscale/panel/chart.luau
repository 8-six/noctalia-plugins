--!strict
-- The traffic of the last minutes: what came in is filled, and what went out is a line over it.

local network = require("../lib/network.luau")

local SAMPLES = 40 -- as many as the service keeps
local LEAST = 50000 -- bytes a second at the top, or the noise of a quiet network would look like traffic
local HEADROOM = 1.1

local M = {}

-- Missing samples are zero, so that the newest is always at the right end.
local function points(history: { number }, top: number): { number }
  local values = table.create(SAMPLES, 0)

  for i, sample in history do
    values[SAMPLES - #history + i] = sample / top
  end

  return values
end

function M.draw(current: network.Network, width: number, height: number): UiNode
  local top = LEAST

  for _, history in { current.receivedHistory, current.sentHistory } do
    for _, sample in history do
      top = math.max(top, sample)
    end
  end

  return ui.graph({
    key = "chart",
    width = width,
    height = height,
    values = points(current.receivedHistory, top * HEADROOM),
    values2 = points(current.sentHistory, top * HEADROOM),
    color = "primary",
    color2 = "tertiary",
    lineWidth = 1.5,
    fillOpacity = 0.2,
  })
end

return table.freeze(M)
