--!strict
-- How full a battery is, as a row of blocks. The share goes from 0 to 1.

local style = require("./style.luau")

local GAP = style.GAP.mark
local RADIUS = 1.5

local M = {}

function M.draw(share: number, color: string, count: number, width: number, height: number): UiNode
  local size = (width - (count - 1) * GAP) / count
  local radius = style.softened(RADIUS)
  local last = math.max(math.round(share * count), if share > 0 then 1 else 0)
  local nodes: { UiNode } = {}

  for i = 1, count do
    nodes[i] =
      ui.box({ width = size, height = height, radius = radius, fill = if i <= last then color else style.TRACK })
  end

  return ui.row({ key = "blocks", width = width, gap = GAP, align = "center" }, nodes)
end

return table.freeze(M)
