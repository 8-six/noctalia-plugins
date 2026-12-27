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
local PATH, SIZE = 92, 130
local BLOCK_PITCH, BLOCK_HEIGHT = 8, 10

local M = {}

local function line(mount: sample.Mount): UiNode
  local path, size = style.text(PATH), style.text(SIZE)
  local room = layout.inside(layout.SIDE) - path - size - 2 * style.GAP.block
  local use = memory.share(mount.usedBytes, mount.totalBytes)

  return ui.row({ key = mount.path, height = style.text(LINE_HEIGHT), gap = style.GAP.block, align = "center" }, {
    text.cell(path, "start", text.value(mount.path, { fontSize = style.DENSE })),
    meter.level(
      room // BLOCK_PITCH,
      room,
      BLOCK_HEIGHT,
      { { share = use, color = meter.color(use, style.color("disks")) } }
    ),
    text.cell(size, "end", text.quiet(`{format.bytes(mount.usedBytes)} / {format.bytes(mount.totalBytes)}`)),
  })
end

-- The height of the lines that `mounts` leave empty.
function M.spareHeight(mounts: { sample.Mount }): number
  return (MOUNTS - math.min(#mounts, MOUNTS)) * (style.text(LINE_HEIGHT) + style.SPACE.sm)
end

function M.draw(disks: sample.Disks): UiNode
  local children = {
    title.draw(noctalia.tr("disks"), {
      text.quiet(noctalia.tr("reading", { rate = format.rate(disks.read) })),
      text.quiet(noctalia.tr("writing", { rate = format.rate(disks.written) })),
    }),
  }

  for index = 1, math.min(#disks.mounts, MOUNTS) do
    table.insert(children, line(disks.mounts[index]))
  end

  return style.card({ key = "disks", width = layout.SIDE, gap = style.SPACE.sm, isFilling = true }, children)
end

return table.freeze(M)
