--!strict
-- Two levels of the same thing in the room of one, for the bar: what runs out soon and what runs out later, or the left
-- side and the right one. Whoever calls picks the colors, because a full level is good for some and bad for others.

local shell = require("./shell.luau")
local tokens = require("./tokens.luau")

-- `mark` is a share too: where the level would be at an even pace.
export type Level = { share: number, color: string, mark: number? }
export type Design = "side" | "stacked" | "joined" | "thin" | "marked" | "columns"
-- "narrow" is for several pairs beside each other, and "vertical" for a bar at the side.
export type Room = "wide" | "narrow" | "vertical"

type Blocks = { count: number, width: number, height: number }
type Draw = (first: Level, second: Level, room: Room) -> UiNode

local GAP, RADIUS = 2, 1.5
local BLOCK = 4 -- wide
local TUBE_WIDTH, TUBE_HEIGHT = 6, 18
local THIN = 3
local MARK_WIDTH, MARK_BEYOND, MARK_COLOR = 2, 4, "on_surface"
-- How many blocks there are, by room.
local COUNTS: { [string]: { [Room]: number } } = {
  side = { wide = 6, narrow = 4, vertical = 4 },
  stacked = { wide = 10, narrow = 6, vertical = 4 },
  joined = { wide = 11, narrow = 7, vertical = 4 },
  thin = { wide = 10, narrow = 6, vertical = 4 },
  marked = { wide = 12, narrow = 7, vertical = 4 },
}

local M = { TRACK = "on_surface/0.16" }

-- How many blocks are on. What is not empty always shows one.
function M.lit(share: number, count: number): number
  local lit = math.round(math.clamp(share, 0, 1) * count)

  return if share > 0 then math.max(lit, 1) else 0
end

local function widthOf(blocks: Blocks): number
  return blocks.count * blocks.width + (blocks.count - 1) * GAP
end

-- The mark lies over what was drawn before it, so it goes back by that width.
local function marked(node: UiNode, level: Level, width: number, height: number): UiNode
  local children: { UiNode } = { node }

  if level.mark then
    table.insert(
      children,
      ui.box({
        key = "mark",
        width = MARK_WIDTH,
        height = height + MARK_BEYOND,
        radius = shell.softened(MARK_WIDTH / 2),
        fill = MARK_COLOR,
        translateX = math.round((width - MARK_WIDTH) * math.clamp(level.mark, 0, 1)) - width,
      })
    )
  end

  return ui.row({ width = width, height = height, align = "center" }, children)
end

local function strip(level: Level, blocks: Blocks): UiNode
  local lit = M.lit(level.share, blocks.count)
  local nodes: { UiNode } = {}

  for i = 1, blocks.count do
    nodes[i] = ui.box({
      width = blocks.width,
      height = blocks.height,
      radius = shell.softened(RADIUS),
      fill = if i <= lit then level.color else M.TRACK,
    })
  end

  return marked(ui.row({ gap = GAP, align = "center" }, nodes), level, widthOf(blocks), blocks.height)
end

function M.line(level: Level, width: number, height: number): UiNode
  return ui.progress({
    progress = math.clamp(level.share, 0, 1),
    fill = level.color,
    track = M.TRACK,
    width = width,
    height = height,
    radius = shell.round(height),
  })
end

local function tube(level: Level): UiNode
  local filled = math.round(TUBE_HEIGHT * math.clamp(level.share, 0, 1))
  local radius = shell.softened(RADIUS)
  local children: { UiNode } = {
    ui.box({ width = TUBE_WIDTH, height = TUBE_HEIGHT - filled, radius = radius, fill = M.TRACK }),
    ui.box({ width = TUBE_WIDTH, height = filled, radius = radius, fill = level.color }),
  }

  if level.mark then
    table.insert(
      children,
      ui.box({
        key = "mark",
        width = TUBE_WIDTH + MARK_BEYOND,
        height = MARK_WIDTH,
        fill = MARK_COLOR,
        translateY = -math.round(TUBE_HEIGHT * math.clamp(level.mark, 0, 1)),
      })
    )
  end

  return ui.column({ width = TUBE_WIDTH, height = TUBE_HEIGHT, align = "center" }, children)
end

local function stacked(design: string, height: number, gap: number): Draw
  return function(first, second, room)
    local blocks = { count = COUNTS[design][room], width = BLOCK, height = height }

    return ui.column({ gap = gap, align = "center" }, { strip(first, blocks), strip(second, blocks) })
  end
end

local DRAWS: { [Design]: Draw } = {
  side = function(first, second, room)
    local blocks = { count = COUNTS.side[room], width = 3, height = 12 }

    return ui.row({ gap = 6, align = "center" }, { strip(first, blocks), strip(second, blocks) })
  end,
  stacked = stacked("stacked", 5, 3),
  joined = stacked("joined", 7, 0),
  thin = function(first, second, room)
    local blocks = { count = COUNTS.thin[room], width = BLOCK, height = 9 }

    return ui.column({ gap = GAP, align = "center" }, {
      strip(first, blocks),
      M.line(second, widthOf(blocks), THIN),
    })
  end,
  -- One strip for both: the second is a single block that stands out.
  marked = function(first, second, room)
    local blocks = { count = COUNTS.marked[room], width = BLOCK, height = 11 }
    local lit, place = M.lit(first.share, blocks.count), math.max(1, M.lit(second.share, blocks.count))
    local nodes: { UiNode } = {}

    for i = 1, blocks.count do
      local isPlace = i == place
      nodes[i] = ui.box({
        width = blocks.width,
        height = if isPlace then 17 else blocks.height,
        radius = shell.softened(RADIUS),
        fill = if isPlace then second.color elseif i <= lit then first.color else M.TRACK,
      })
    end

    return marked(ui.row({ gap = GAP, align = "center" }, nodes), first, widthOf(blocks), 13)
  end,
  columns = function(first, second)
    return ui.row({ gap = 3, align = "center" }, { tube(first), tube(second) })
  end,
}

function M.draw(design: Design, first: Level, second: Level, room: Room): UiNode
  -- Two strips beside each other are wider than a bar at the side.
  local fitting: Design = if room == "vertical" and design == "side" then "columns" else design

  return DRAWS[fitting](first, second, room)
end

-- A pill that the first level fills, with words over it and the second level as a line below them.
function M.pill(first: Level, second: Level, words: { UiNode }, width: number): UiNode
  local height = shell.text(24)
  local radius = shell.radius(tokens.RADIUS.lg)
  local filled = math.round(width * math.clamp(first.share, 0, 1))
  local back = -width -- what the words have to go back by to lie over the rest
  local children: { UiNode } = {
    ui.row({ key = "track", width = width, height = height, radius = radius, fill = "on_surface/0.1", clip = true }, {
      ui.box({ width = filled, height = height, radius = radius, fill = `{first.color}/0.35` }),
    }),
  }

  if first.mark then
    table.insert(
      children,
      ui.box({
        key = "mark",
        width = MARK_WIDTH,
        height = height,
        fill = `{MARK_COLOR}/0.4`,
        translateX = math.round((width - MARK_WIDTH) * math.clamp(first.mark, 0, 1)) - width,
      })
    )
    back -= MARK_WIDTH
  end

  table.insert(
    children,
    ui.column(
      { key = "words", width = width, height = height, align = "center", justify = "center", translateX = back },
      {
        ui.row({ gap = 5, align = "center" }, words),
        M.line(second, width - 2 * tokens.SPACE.md, GAP),
      }
    )
  )

  return ui.row({ width = width, height = height, align = "center" }, children)
end

return table.freeze(M)
