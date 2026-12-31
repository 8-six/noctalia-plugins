--!strict
-- A meter of how far work is, or one that runs when nobody knows.

local style = require("./style.luau")

local BLOCK_GAP = style.GAP.mark
local BLOCK_RADIUS = 1.5
local BLOCK_PITCH, TICK_PITCH = 9, 5
local BAR = 6
local PART = 0.35 -- of the track, for the piece that runs along it

local M = {}

-- Lit after `first` and up to `last`.
local function blocks(first: number, last: number, count: number, color: string, width: number, height: number): UiNode
  local size = (width - (count - 1) * BLOCK_GAP) / count
  local radius = style.softened(BLOCK_RADIUS)
  local nodes: { UiNode } = {}

  for i = 1, count do
    local isLit = i > first and i <= last
    nodes[i] = ui.box({ width = size, height = height, radius = radius, fill = if isLit then color else style.TRACK })
  end

  return ui.row({ key = "blocks", width = width, gap = BLOCK_GAP, align = "center" }, nodes)
end

-- `at` is where the piece starts.
local function bar(at: number, piece: number, color: string, width: number): UiNode
  local radius = style.round(BAR)

  return ui.row({ key = "bar", width = width, height = BAR, radius = radius, fill = style.TRACK, clip = true }, {
    ui.box({
      width = piece,
      height = BAR,
      radius = radius,
      fill = color,
      translateX = at,
    }),
  })
end

local function draw(first: number, last: number, color: string, width: number, height: number): UiNode
  local kind = style.meter()

  if kind == "bars" then
    return ui.row(
      { key = "bars", height = height, align = "center" },
      { bar(first * width, (last - first) * width, color, width) }
    )
  end

  local count = width // (if kind == "ticks" then TICK_PITCH else BLOCK_PITCH)

  return blocks(first * count, last * count, count, color, width, height)
end

-- `position` goes from 0 to 1, and the piece is out of sight at both ends.
function M.running(position: number, color: string, width: number, height: number): UiNode
  local last = position * (1 + PART)

  return draw(last - PART, last, color, width, height)
end

-- `share` is from 0 to 1.
function M.level(share: number, color: string, width: number, height: number): UiNode
  return draw(0, share, color, width, height)
end

return table.freeze(M)
