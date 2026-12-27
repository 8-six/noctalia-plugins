--!strict
-- How full something is: a bar, a tube or a row of blocks. Shares go from 0 to 1.

local style = require("./style.luau")

export type Part = { share: number, color: UiColor }

local HOT = 0.9
local BLOCK_GAP = style.GAP.mark
local BLOCK_RADIUS = 1.5
local BAR = 6
local TICK_PITCH = 5

local M = {}

-- `color`, until there is almost nothing left.
function M.color(share: number, color: UiColor): UiColor
  return if share >= HOT then "error" else color
end

function M.bar(share: number, color: UiColor, width: number, height: number): UiNode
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
function M.tube(share: number, color: UiColor, width: number, height: number): UiNode
  local radius = style.round(width)

  return ui.column({ width = width, height = height, radius = radius, fill = style.TRACK, justify = "end" }, {
    ui.box({
      width = width,
      height = math.max(math.round(height * math.clamp(share, 0, 1)), width),
      radius = radius,
      fill = color,
    }),
  })
end

-- The last block of each part, counted from the first of all. The first part always shows something.
local function ends(count: number, parts: { Part }): { number }
  local lasts: { number } = {}
  local sum = 0

  for i, part in parts do
    sum += part.share
    lasts[i] = math.round(sum * count)
  end

  if parts[1].share > 0 then
    lasts[1] = math.max(lasts[1], 1)
  end

  return lasts
end

local function blocks(count: number, width: number, height: number, parts: { Part }): UiNode
  local lasts = ends(count, parts)
  local size = (width - (count - 1) * BLOCK_GAP) / count
  local radius = style.softened(BLOCK_RADIUS)
  local nodes: { UiNode } = {}

  for i = 1, count do
    local color = style.TRACK

    for part, last in lasts do
      if i <= last then
        color = parts[part].color
        break
      end
    end

    nodes[i] = ui.box({ width = size, height = height, radius = radius, fill = color })
  end

  return ui.row({ key = "blocks", width = width, gap = BLOCK_GAP, align = "center" }, nodes)
end

-- One pill per part, and one for what is free.
local function pills(width: number, height: number, parts: { Part }): UiNode
  local radius = style.round(height)
  local left = width
  local nodes: { UiNode } = {}

  for i, part in parts do
    local size = math.min(math.max(math.round(part.share * width), height), left)
    left = math.max(left - size - BLOCK_GAP, 0)
    nodes[i] = ui.box({ key = `part{i}`, width = size, height = height, radius = radius, fill = part.color })
  end

  if left > height then
    table.insert(nodes, ui.box({ key = "free", width = left, height = height, radius = radius, fill = style.TRACK }))
  end

  return ui.row({ key = "pills", width = width, gap = BLOCK_GAP, align = "center" }, nodes)
end

-- In the style of the settings. The parts follow one another, as memory in use and its cache do. `count` is of the
-- blocks, and every style takes the same height.
function M.level(count: number, width: number, height: number, parts: { Part }): UiNode
  local kind = style.meter()

  if kind == "bars" then
    return ui.row({ key = "bars", height = height, align = "center" }, { pills(width, BAR, parts) })
  elseif kind == "ticks" then
    return blocks(math.max(width // TICK_PITCH, 1), width, height, parts)
  end

  return blocks(count, width, height, parts)
end

return table.freeze(M)
