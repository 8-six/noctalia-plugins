--!strict
-- What the settings of a bar widget ask for, each within what can be drawn.

export type Design = "blocks" | "bar" | "number"
export type Position = "right" | "left" | "below" | "above" -- of the meter, from the icon
export type Resource = "processor" | "memory" | "graphics" | "disk"

export type Options = {
  design: Design,
  position: Position,
  isUpright: boolean, -- the meter fills from below
  count: number,
  length: number, -- of a block, or of the whole bar, in the direction it fills
  thickness: number,
  gap: number, -- between two blocks
  hasIcon: boolean,
  iconSize: number,
  hasNumber: boolean,
  spacing: number, -- between two resources
  resources: { Resource },
}

type Read = (key: string) -> any

local ALL: { Resource } = { "processor", "memory", "graphics", "disk" }
local DESIGNS: { [string]: Design? } = { blocks = "blocks", bar = "bar", number = "number", underline = "bar" }
local POSITIONS: { [string]: Position? } = { right = "right", left = "left", below = "below", above = "above" }
local ACROSS = 24 -- the room across the bar, whose thickness no widget knows

local M = {}

local function number(read: Read, key: string, default: number, low: number, high: number): number
  return math.clamp(tonumber(read(key)) or default, low, high)
end

-- A bar at the side has no width for a meter beside the icon.
local function positionOf(read: Read, isVertical: boolean): Position
  local wanted = POSITIONS[tostring(read("position"))]

  -- The name that a bar under the icon had.
  if wanted == nil and read("design") == "underline" then
    return "below"
  end

  return wanted or (if isVertical then "below" else "right")
end

-- What is between the blocks shrinks, and then the blocks, until they fit across the bar. In whole pixels, or some would
-- look closer than others.
local function fit(own: Options)
  local count = if own.design == "blocks" then own.count else 1
  local free = ACROSS - count * own.length

  if free < (count - 1) * own.gap then
    own.gap = math.clamp(if count > 1 then free // (count - 1) else 0, math.min(1, own.gap), own.gap)
    own.length = math.min(own.length, math.max(1, (ACROSS - (count - 1) * own.gap) // count))
  end

  own.length = math.min(own.length, ACROSS)
end

function M.read(read: Read, isVertical: boolean): Options
  local design = DESIGNS[tostring(read("design"))] or "blocks"
  local isBar = design == "bar"
  local resources: { Resource } = {}

  for _, resource in ALL do
    local isWanted = read(`show_{resource}`)

    if isWanted == true or (isWanted == nil and resource ~= "disk") then
      table.insert(resources, resource)
    end
  end

  local own: Options = {
    design = design,
    position = positionOf(read, isVertical),
    isUpright = read("direction") == "up",
    count = number(read, "blocks", 6, 2, 30),
    length = if isBar then number(read, "bar_length", 28, 6, 300) else number(read, "block_length", 5, 1, 40),
    thickness = if isBar then number(read, "bar_thickness", 4, 1, 30) else number(read, "block_thickness", 10, 1, 30),
    gap = number(read, "block_gap", 2, 0, 12),
    hasIcon = read("show_icon") ~= false,
    iconSize = number(read, "icon_size", 15, 8, 32),
    hasNumber = design == "number" or read("show_number") == true,
    spacing = number(read, "spacing", 14, 0, 60),
    resources = resources,
  }

  if own.isUpright ~= isVertical then
    fit(own)
  end

  return own
end

-- How many blocks are on. What is not empty always shows one.
function M.lit(share: number, count: number): number
  local lit = math.round(math.clamp(share, 0, 1) * count)

  return if share > 0 then math.max(lit, 1) else lit
end

return table.freeze(M)
