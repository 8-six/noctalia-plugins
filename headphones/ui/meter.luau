--!strict
-- How full a battery is: a bar, a tube or a row of blocks. Shares go from 0 to 1.

local style = require("./style.luau")

local BLOCK_GAP = style.GAP.mark
local BLOCK_RADIUS = 1.5
local BAR = 6
local TICK_PITCH = 5

local M = {}

function M.bar(share: number, color: string, width: number, height: number): UiNode
  return ui.progress({
    key = "bar",
    progress = math.clamp(share, 0, 1),
    fill = color,
    track = style.TRACK,
    width = width,
    height = height,
    radius = style.round(height),
  })
end

-- It fills from below. An empty one still shows a dot.
function M.tube(share: number, color: string, width: number, height: number): UiNode
  local radius = style.round(width)

  return ui.column({
    key = "tube",
    width = width,
    height = height,
    radius = radius,
    fill = style.TRACK,
    justify = "end",
  }, {
    ui.box({
      width = width,
      height = math.max(math.round(height * math.clamp(share, 0, 1)), width),
      radius = radius,
      fill = color,
    }),
  })
end

local function blocks(share: number, color: string, count: number, width: number, height: number): UiNode
  local size = (width - (count - 1) * BLOCK_GAP) / count
  local radius = style.softened(BLOCK_RADIUS)
  local last = math.max(math.round(share * count), if share > 0 then 1 else 0)
  local nodes: { UiNode } = {}

  for i = 1, count do
    nodes[i] =
      ui.box({ width = size, height = height, radius = radius, fill = if i <= last then color else style.TRACK })
  end

  return ui.row({ key = "blocks", width = width, gap = BLOCK_GAP, align = "center" }, nodes)
end

-- In the style of the settings, all of one height. `count` is of the blocks.
function M.level(share: number, color: string, count: number, width: number, height: number): UiNode
  local kind = style.meter()

  if kind == "bars" then
    return ui.row({ key = "bars", height = height, align = "center" }, { M.bar(share, color, width, BAR) })
  elseif kind == "ticks" then
    return blocks(share, color, math.max(width // TICK_PITCH, 1), width, height)
  end

  return blocks(share, color, count, width, height)
end

return table.freeze(M)
