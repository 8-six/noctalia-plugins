--!strict
-- The card of the disks: what the main one does, and how full all of them are.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local MOUNTS = 4
local LINE_HEIGHT = 20
local PATH, SIZE, SIZE_LEAST = 92, 130, 320 -- the last is of the line
local NUMBER = 54 -- room for one beside the model, on average
local BLOCK_PITCH, BLOCK_HEIGHT = 8, 10

local FILESYSTEM_LEAST = 340 -- width with room for it beside the model
local WORDS_LEAST = 200
local CHART_LEAST = 48

local M = {}

function M.lineHeight(): number
  return style.text(LINE_HEIGHT)
end

function M.line(mount: sample.Mount, width: number): UiNode
  local path, size = style.text(PATH), style.text(SIZE)
  local hasSize = width >= SIZE_LEAST
  local room = width - path - style.GAP.block - (if hasSize then size + style.GAP.block else 0)
  local use = memory.share(mount.usedBytes, mount.totalBytes)

  return ui.row({ key = mount.path, height = M.lineHeight(), gap = style.GAP.block, align = "center" }, {
    text.cell(path, "start", text.value(mount.path, { fontSize = style.DENSE })),
    meter.level(
      room // BLOCK_PITCH,
      room,
      BLOCK_HEIGHT,
      { { share = use, color = meter.color(use, style.color("disks")) } }
    ),
    if hasSize
      then text.cell(size, "end", text.quiet(`{format.bytes(mount.usedBytes)} / {format.bytes(mount.totalBytes)}`))
      else ui.spacer({}),
  })
end

-- The main disk: what it is at the start, and how it is at the end.
function M.about(disks: sample.Disks, width: number): UiNode
  local main = disks.mounts[1]
  local numbers = { text.quiet(noctalia.tr("active", { share = format.percent(disks.activity) })) }

  if width >= FILESYSTEM_LEAST then
    table.insert(numbers, 1, text.quiet(main.filesystem))
  end

  if disks.celsius then
    table.insert(numbers, text.quiet(format.degrees(disks.celsius)))
  end

  local room = width - #numbers * (style.text(NUMBER) + style.SPACE.md)
  local children = {
    text.cell(room, "start", text.quiet(disks.model or "")),
    ui.spacer({ flexGrow = 1 }),
  }
  table.move(numbers, 1, #numbers, #children + 1, children)

  return ui.row({ key = "about", height = M.lineHeight(), gap = style.SPACE.md, align = "center" }, children)
end

-- With one letter for each in a narrow card.
function M.rates(disks: sample.Disks, width: number): { UiNode }
  local isNarrow = width < WORDS_LEAST

  return {
    text.quiet(noctalia.tr(if isNarrow then "reading_short" else "reading", { rate = format.rate(disks.read) })),
    text.quiet(noctalia.tr(if isNarrow then "writing_short" else "writing", { rate = format.rate(disks.written) })),
  }
end

-- The height of the lines that `mounts` leave empty.
function M.spareHeight(mounts: { sample.Mount }): number
  return (MOUNTS - math.min(#mounts, MOUNTS)) * (style.text(LINE_HEIGHT) + style.SPACE.sm)
end

-- A card with every disk but the main one.
function M.others(disks: sample.Disks, width: number): UiNode
  local lines: { UiNode } = {}

  for index = 2, #disks.mounts do
    lines[index - 1] = M.line(disks.mounts[index], layout.inside(width))
  end

  return style.card({ key = "others", width = width, gap = style.SPACE.sm }, lines)
end

-- As many of the disks as fit, and the history of the main one in what is left. Without a height, it takes what the column
-- leaves.
function M.draw(disks: sample.Disks, history: histories.History, width: number, height: number?): UiNode
  local inner = layout.inside(width)
  local pitch = M.lineHeight() + style.SPACE.sm
  local room = if height then layout.inside(height) - title.height() else (MOUNTS + 1) * pitch
  local count = math.clamp(room // pitch - 1, 1, math.min(#disks.mounts, MOUNTS))
  local left = room - (count + 1) * pitch - style.SPACE.sm
  local children = { title.draw(noctalia.tr("disks"), M.rates(disks, inner), inner) }

  if height and left >= CHART_LEAST then
    table.insert(children, chart.mirrored(inner, left - 1, history.read, history.written, 0.5))
  end

  if room >= 2 * pitch then
    table.insert(children, M.about(disks, inner))
  end

  for index = 1, count do
    table.insert(children, M.line(disks.mounts[index], inner))
  end

  return style.card({
    key = "disks",
    width = width,
    height = height,
    gap = style.SPACE.sm,
    isFilling = height == nil,
  }, children)
end

return table.freeze(M)
