--!strict
-- The card of the memory: in use, cache and swap.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")

local GAP = style.GAP
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 14
local LEGEND_HEIGHT = 16
local GRAPH_LEAST, SWAP_LEAST = 36, 300 -- a height and a width
local SWATCH, SWATCH_RADIUS = 8, 2.5
local CACHE = 0.35 -- of the color of the memory in use

local M = {}

local function legend(name: string, color: UiColor, value: string): UiNode
  return ui.row({ key = name, gap = GAP.icon, align = "center" }, {
    ui.box({ width = SWATCH, height = SWATCH, radius = style.softened(SWATCH_RADIUS), fill = color }),
    label.quiet(name),
    label.value(value, { fontSize = style.TYPE.dense, fontWeight = "medium" }),
  })
end

function M.height(): number
  return 2 * GAP.card + title.height() + BLOCK_HEIGHT + style.text(LEGEND_HEIGHT) + 2 * GAP.block
end

-- What is left of the height is for the graph of the last minutes.
function M.draw(current: memory.Memory, history: histories.History, width: number, height: number): UiNode
  local inner = layout.inside(width)
  local graphHeight = height - M.height() - GAP.block
  local color = style.color("memory")
  local faded = `{color}/{CACHE}`
  local total = current.totalBytes
  local used, cache = memory.share(current.usedBytes, total), memory.share(current.cacheBytes, total)
  local hasSwap = current.swapTotalBytes > 0
  local swap = memory.share(current.swapUsedBytes, current.swapTotalBytes)

  local parts = {
    legend(noctalia.tr("in_use"), color, format.percent(used)),
    legend(noctalia.tr("cache"), faded, format.bytes(current.cacheBytes)),
    ui.spacer({ flexGrow = 1 }),
  }

  if inner >= SWAP_LEAST then
    local value = if hasSwap then format.percent(swap) else format.UNKNOWN
    table.insert(parts, label.quiet(noctalia.tr("swap")))
    table.insert(parts, label.value(value, { fontSize = style.TYPE.dense, fontWeight = "medium" }))
  end

  local children = {
    title.draw(noctalia.tr("memory"), {
      label.value(`{format.bytes(current.usedBytes)} / {format.bytes(total)}`, { fontWeight = "semibold" }),
    }, inner),
    meter.level(inner // BLOCK_PITCH, inner, BLOCK_HEIGHT, {
      { share = used, color = meter.color(used, color) },
      { share = cache, color = faded },
    }),
    ui.row({ key = "legend", height = style.text(LEGEND_HEIGHT), gap = GAP.card, align = "center" }, parts),
  }

  if graphHeight >= GRAPH_LEAST then
    table.insert(
      children,
      2,
      chart.draw({
        width = inner,
        height = graphHeight,
        points = histories.points(history.memory, 1),
        color = color,
        hasGrid = true,
      })
    )
  end

  return style.card({ key = "memory", width = width, height = height }, children)
end

return table.freeze(M)
