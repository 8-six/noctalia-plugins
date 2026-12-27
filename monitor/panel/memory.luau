--!strict
-- The card of the memory: in use, cache and swap.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local GAP = style.GAP
local BLOCKS, BLOCK_HEIGHT = 44, 14
local SWATCH, SWATCH_RADIUS = 8, 2.5
local CACHE = 0.35 -- of the color of the memory in use

local M = {}

local function legend(name: string, color: UiColor, value: string): UiNode
  return ui.row({ key = name, gap = GAP.icon, align = "center" }, {
    ui.box({ width = SWATCH, height = SWATCH, radius = style.softened(SWATCH_RADIUS), fill = color }),
    text.quiet(name),
    text.value(value, { fontSize = style.DENSE, fontWeight = "medium" }),
  })
end

-- With a `graphHeight` it also has the graph of the last minutes.
function M.draw(current: memory.Memory, history: histories.History, graphHeight: number?): UiNode
  local color = style.color("memory")
  local faded = `{color}/{CACHE}`
  local total = current.totalBytes
  local used, cache = memory.share(current.usedBytes, total), memory.share(current.cacheBytes, total)
  local hasSwap = current.swapTotalBytes > 0
  local swap = memory.share(current.swapUsedBytes, current.swapTotalBytes)

  local children = {
    title.draw(noctalia.tr("memory"), {
      text.value(`{format.bytes(current.usedBytes)} / {format.bytes(total)}`, { fontWeight = "semibold" }),
    }),
    meter.level(BLOCKS, layout.inside(layout.SIDE), BLOCK_HEIGHT, {
      { share = used, color = meter.color(used, color) },
      { share = cache, color = faded },
    }),
    ui.row({ key = "legend", gap = GAP.card, align = "center" }, {
      legend(noctalia.tr("in_use"), color, format.percent(used)),
      legend(noctalia.tr("cache"), faded, format.bytes(current.cacheBytes)),
      ui.spacer({ flexGrow = 1 }),
      text.quiet(noctalia.tr("swap")),
      text.value(if hasSwap then format.percent(swap) else format.UNKNOWN, {
        fontSize = style.DENSE,
        fontWeight = "medium",
      }),
    }),
  }

  if graphHeight then
    table.insert(
      children,
      2,
      chart.draw({
        width = layout.inside(layout.SIDE),
        height = graphHeight,
        points = histories.points(history.memory, 1),
        color = color,
        hasGrid = true,
      })
    )
  end

  return style.card({ key = "memory", width = layout.SIDE }, children)
end

return table.freeze(M)
