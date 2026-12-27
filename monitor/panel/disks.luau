--!strict
-- The card of the disks: what they read and write, and how full they are.

local format = require("../lib/format.luau")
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
local BLOCK_PITCH, BLOCK_HEIGHT = 8, 10

local M = {}

local function line(mount: sample.Mount, width: number): UiNode
  local path, size = style.text(PATH), style.text(SIZE)
  local hasSize = width >= SIZE_LEAST
  local room = width - path - style.GAP.block - (if hasSize then size + style.GAP.block else 0)
  local use = memory.share(mount.usedBytes, mount.totalBytes)

  return ui.row({ key = mount.path, height = style.text(LINE_HEIGHT), gap = style.GAP.block, align = "center" }, {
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

-- The height of the lines that `mounts` leave empty.
function M.spareHeight(mounts: { sample.Mount }): number
  return (MOUNTS - math.min(#mounts, MOUNTS)) * (style.text(LINE_HEIGHT) + style.SPACE.sm)
end

-- As many of the disks as fit. Without a height, it takes what the column leaves.
function M.draw(disks: sample.Disks, width: number, height: number?): UiNode
  local inner = layout.inside(width)
  local most = MOUNTS

  if height then
    most = (layout.inside(height) - title.height()) // (style.text(LINE_HEIGHT) + style.SPACE.sm)
  end

  local children = {
    title.draw(noctalia.tr("disks"), {
      text.quiet(noctalia.tr("reading", { rate = format.rate(disks.read) })),
      text.quiet(noctalia.tr("writing", { rate = format.rate(disks.written) })),
    }, inner),
  }

  for index = 1, math.min(#disks.mounts, most) do
    table.insert(children, line(disks.mounts[index], inner))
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
