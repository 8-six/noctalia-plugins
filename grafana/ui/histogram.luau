--!strict
-- The history of one value as columns, as in the Monitor plugin.

local style = require("./style.luau")

local GAP, RADIUS = 2, 1.5
local PITCH, LEAST = 7, 2

local M = {}

-- Each column is the highest of a few heights, so that a short peak still shows.
function M.draw(heights: { number }, width: number, height: number, color: string): UiNode
  local size = math.max(math.ceil(#heights * PITCH / math.max(width, 1)), 1)
  local count = math.max(#heights // size, 1)
  local pitch = math.max((width + GAP) / count, GAP + 1)
  local radius = style.softened(RADIUS)
  local nodes = table.create(count) :: { UiNode }

  for i = 1, count do
    local highest = LEAST

    for k = (i - 1) * size + 1, math.min(i * size, #heights) do
      highest = math.max(highest, heights[k])
    end

    -- The host rounds each width, and the sum of many would pass the edge.
    local column = math.round(i * pitch) - math.round((i - 1) * pitch) - GAP
    nodes[i] = ui.box({ width = column, height = math.round(highest), radius = radius, fill = color })
  end

  return ui.row({ key = "columns", width = width, height = height, gap = GAP, align = "end" }, nodes)
end

return table.freeze(M)
