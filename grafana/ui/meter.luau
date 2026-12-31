--!strict
-- How full something is, in blocks, as the Monitor plugin draws it.

local palette = require("./palette.luau")
local style = require("./style.luau")

-- From `from` to 1, the free part is in the color of a limit.
export type Limit = { from: number, color: string }

export type Level = { share: number, color: string, width: number, height: number, limit: Limit? }

local GAP, RADIUS = 2, 1.5
local PITCH = 9
local LIMIT_ALPHA = 0.28

local M = {}

local function trackAt(level: Level, place: number): string
  local limit = level.limit
  return if limit and place > limit.from then palette.alpha(limit.color, LIMIT_ALPHA) else style.TRACK
end

-- `blocks` is how many, or nil for as many as fit.
function M.level(level: Level, blocks: number?): UiNode
  local count = blocks or math.max(level.width // PITCH, 1)
  local size = (level.width - (count - 1) * GAP) / count
  local filled = math.round(level.share * count)
  local radius = style.softened(RADIUS)
  local nodes = table.create(count) :: { UiNode }

  if level.share > 0 then
    filled = math.max(filled, 1)
  end

  for i = 1, count do
    local color = if i <= filled then level.color else trackAt(level, (i - 0.5) / count)
    nodes[i] = ui.box({ width = size, height = level.height, radius = radius, fill = color })
  end

  return ui.row({ key = "blocks", width = level.width, height = level.height, gap = GAP, align = "center" }, nodes)
end

return table.freeze(M)
