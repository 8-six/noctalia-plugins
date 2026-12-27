--!strict
-- How full something is, drawn as in the Monitor plugin: blocks, bars, ticks or a tube.

local looks = require("../lib/look.luau")
local palette = require("./palette.luau")
local style = require("./style.luau")

-- From `from` to 1, the free part is in the color of a limit.
export type Limit = { from: number, color: string }

export type Level = { share: number, color: string, width: number, height: number, limit: Limit? }

local GAP, RADIUS = 2, 1.5
local BLOCK_PITCH, TICK_PITCH = 9, 5
local BAR = 6
local LIMIT_ALPHA = 0.28

local M = { TRACK = "outline_variant/0.55" }

local function trackAt(level: Level, place: number): string
  local limit = level.limit
  return if limit and place > limit.from then palette.alpha(limit.color, LIMIT_ALPHA) else M.TRACK
end

local function blocks(level: Level, count: number): UiNode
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

function M.bar(share: number, color: string, width: number, height: number): UiNode
  return ui.progress({
    key = "bar",
    progress = math.clamp(share, 0, 1),
    fill = color,
    track = M.TRACK,
    width = width,
    height = height,
    radius = style.round(height),
  })
end

-- It fills from below. An empty one still shows a dot.
function M.tube(share: number, color: string, width: number, height: number): UiNode
  local radius = style.round(width)

  return ui.column({ width = width, height = height, radius = radius, fill = M.TRACK, justify = "end" }, {
    ui.box({
      width = width,
      height = math.max(math.round(height * math.clamp(share, 0, 1)), width),
      radius = radius,
      fill = color,
    }),
  })
end

-- In the style of the settings. Every style takes the same height.
function M.level(kind: looks.Meter, level: Level, count: number?): UiNode
  if kind == "bars" then
    local bar = M.bar(level.share, level.color, level.width, BAR)
    return ui.row({ key = "bars", width = level.width, height = level.height, align = "center" }, { bar })
  elseif kind == "ticks" then
    return blocks(level, math.max(level.width // TICK_PITCH, 1))
  end

  return blocks(level, count or math.max(level.width // BLOCK_PITCH, 1))
end

return table.freeze(M)
