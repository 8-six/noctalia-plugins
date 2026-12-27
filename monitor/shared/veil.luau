--!strict
-- A corner of a card that fades into the card's own color, for what lies over it. The host has no gradient, so this is
-- made of boxes over each other, each smaller than the last one. Strips side by side would show their seams.

local stack = require("./stack.luau")

type Props = {
  key: string,
  width: number, -- of what lies over it, with the margin to the right
  height: number, -- the same, with the margin above
  opacity: number,
}

local COLOR = "surface_container"
local ACROSS, DOWN = 56, 20 -- how far it fades, before what lies over it and below
local STEPS, SOLID = 14, 3 -- a theme can make the color itself translucent, so the last boxes repeat
local RADIUS = 14
local MOST = 0.97

local M = { ACROSS = ACROSS }

-- Without an edge at either end.
local function ease(at: number): number
  return at * at * (3 - 2 * at)
end

function M.draw(props: Props): UiNode
  local width, height = props.width + ACROSS, props.height + DOWN
  local layers: { UiNode } = {}
  local reached = 0

  for i = 1, STEPS + SOLID do
    local at = math.min(i / STEPS, 1)
    local goal = MOST * ease(at)
    local own = if i > STEPS then MOST else 1 - (1 - goal) / (1 - reached)
    reached = goal

    local box = ui.box({
      key = `{i}`,
      width = width - at * ACROSS,
      height = height - at * DOWN,
      radius = RADIUS,
      fill = COLOR,
      opacity = own * props.opacity,
    })
    layers[i] = stack.at(at * ACROSS, 0, box)
  end

  return stack.new(width, height, layers, props.key)
end

return table.freeze(M)
