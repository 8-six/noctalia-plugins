--!strict
-- The card of the GPU.

local format = require("../lib/format.luau")
local layout = require("./layout.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local BLOCKS, BLOCK_HEIGHT = 44, 10

local M = {}

function M.draw(graphics: sample.Graphics): UiNode
  local use = graphics.use or 0
  local total = graphics.totalBytes
  local used = if total then `{format.bytes(graphics.usedBytes or 0)} / {format.bytes(total)}` else ""

  return style.card({ key = "graphics", width = layout.SIDE, gap = style.SPACE.sm }, {
    title.draw(noctalia.tr("graphics"), {
      text.quiet(format.degrees(graphics.celsius)),
      text.quiet(used),
      text.value(format.percent(use), { fontWeight = "semibold" }),
    }),
    meter.level(BLOCKS, layout.inside(layout.SIDE), BLOCK_HEIGHT, {
      { share = use, color = meter.color(use, style.color("graphics")) },
    }),
  })
end

return table.freeze(M)
