--!strict
-- A meter that runs, for work whose progress nobody knows.

local style = require("./style.luau")

local BLOCK_GAP = style.GAP.mark
local BLOCK_RADIUS = 1.5
local BLOCK_PITCH, TICK_PITCH = 9, 5
local BAR = 6
local PART = 0.35 -- of the track, for the piece that runs along it

local M = {}

local function blocks(position: number, color: string, count: number, width: number, height: number): UiNode
  local size = (width - (count - 1) * BLOCK_GAP) / count
  local radius = style.softened(BLOCK_RADIUS)
  local last = position * (1 + PART) * count
  local first = last - PART * count
  local nodes: { UiNode } = {}

  for i = 1, count do
    local isLit = i > first and i <= last
    nodes[i] = ui.box({ width = size, height = height, radius = radius, fill = if isLit then color else style.TRACK })
  end

  return ui.row({ key = "blocks", width = width, gap = BLOCK_GAP, align = "center" }, nodes)
end

local function bar(position: number, color: string, width: number): UiNode
  local piece = width * PART
  local radius = style.round(BAR)

  return ui.row({ key = "bar", width = width, height = BAR, radius = radius, fill = style.TRACK, clip = true }, {
    ui.box({
      width = piece,
      height = BAR,
      radius = radius,
      fill = color,
      translateX = position * (width + piece) - piece,
    }),
  })
end

-- `position` goes from 0 to 1, and the piece is out of sight at both ends.
function M.running(position: number, color: string, width: number, height: number): UiNode
  local kind = style.meter()

  if kind == "bars" then
    return ui.row({ key = "bars", height = height, align = "center" }, { bar(position, color, width) })
  end

  local pitch = if kind == "ticks" then TICK_PITCH else BLOCK_PITCH

  return blocks(position, color, width // pitch, width, height)
end

return table.freeze(M)
