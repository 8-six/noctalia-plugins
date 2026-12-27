--!strict
-- The card of the memory: in use, cache and swap.

local format = require("../lib/format.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local GAP = style.GAP
local BLOCKS, BLOCK_HEIGHT = 44, 14
local SWATCH, SWATCH_RADIUS = 8, 2.5
local USED, CACHE = "tertiary", "tertiary/0.35"

local M = {}

local function legend(name: string, color: UiColor, value: string): UiNode
  return ui.row({ key = name, gap = GAP.icon, align = "center" }, {
    ui.box({ width = SWATCH, height = SWATCH, radius = style.softened(SWATCH_RADIUS), fill = color }),
    text.quiet(name),
    text.value(value, { fontSize = style.DENSE, fontWeight = "medium" }),
  })
end

function M.draw(current: memory.Memory): UiNode
  local total = current.totalBytes
  local used, cache = memory.share(current.usedBytes, total), memory.share(current.cacheBytes, total)
  local hasSwap = current.swapTotalBytes > 0
  local swap = memory.share(current.swapUsedBytes, current.swapTotalBytes)

  return style.card({ key = "memory", width = layout.SIDE }, {
    title.draw(noctalia.tr("memory"), {
      text.value(`{format.bytes(current.usedBytes)} / {format.bytes(total)}`, { fontWeight = "semibold" }),
    }),
    meter.blocks(BLOCKS, layout.inside(layout.SIDE), BLOCK_HEIGHT, {
      { share = used, color = meter.color(used, USED) },
      { share = cache, color = CACHE },
    }),
    ui.row({ key = "legend", gap = GAP.card, align = "center" }, {
      legend(noctalia.tr("in_use"), USED, format.percent(used)),
      legend(noctalia.tr("cache"), CACHE, format.bytes(current.cacheBytes)),
      ui.spacer({ flexGrow = 1 }),
      text.quiet(noctalia.tr("swap")),
      text.value(if hasSwap then format.percent(swap) else format.UNKNOWN, {
        fontSize = style.DENSE,
        fontWeight = "medium",
      }),
    }),
  })
end

return table.freeze(M)
