--!strict
-- The card of the GPU.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local meter = require("../ui/meter.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")

local BLOCK_PITCH, BLOCK_HEIGHT = 9, 10
local GRAPH_LEAST = 30

local M = {}

function M.height(): number
  return 2 * style.GAP.card + title.height() + style.SPACE.sm + BLOCK_HEIGHT
end

-- What is left of the height is for the graph of the last minutes.
function M.draw(graphics: sample.Graphics, history: histories.History, width: number, height: number): UiNode
  local inner = layout.inside(width)
  local graphHeight = height - M.height() - style.SPACE.sm
  local use = graphics.use or 0
  local total = graphics.totalBytes
  local used = if total then `{format.bytes(graphics.usedBytes or 0)} / {format.bytes(total)}` else ""

  local children = {
    title.draw(noctalia.tr("graphics"), {
      label.quiet(format.degrees(graphics.celsius)),
      label.quiet(used),
      label.value(format.percent(use), { fontWeight = "semibold" }),
    }, inner),
    meter.level(inner // BLOCK_PITCH, inner, BLOCK_HEIGHT, {
      { share = use, color = meter.color(use, style.color("graphics")) },
    }),
  }

  if graphHeight >= GRAPH_LEAST then
    local points = histories.points(history.graphics, 1)
    local graph = chart.draw({ width = inner, height = graphHeight, points = points, color = style.color("graphics") })
    table.insert(children, 2, graph)
  end

  return style.card({ key = "graphics", width = width, height = height, gap = style.SPACE.sm }, children)
end

return table.freeze(M)
