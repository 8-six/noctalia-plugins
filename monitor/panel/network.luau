--!strict
-- The card of the network: what arrives above the line and what leaves below it, on one scale.

local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")

local ARROW = 13
local RECEIVED_PART = 0.6 -- of the height, since more arrives than leaves
local LINE_WIDTH, AREA = 1.5, 0.2
local HALF_TURN = 180

local M = {}

local function rate(key: string, glyph: string, color: UiColor, bytes: number): UiNode
  return ui.row({ key = key, gap = style.SPACE.xs, align = "center" }, {
    ui.glyph({ name = glyph, size = ARROW, color = color }),
    text.value(format.rate(bytes)),
  })
end

-- `height` is of the graphs.
function M.draw(network: sample.Network, history: histories.History, height: number): UiNode
  local width = layout.inside(layout.SIDE)
  local scale = histories.networkScale(history)
  local above = math.round(height * RECEIVED_PART)

  return style.card({ key = "network", width = layout.SIDE }, {
    title.draw(noctalia.tr("network"), {
      rate("received", "arrow-down", "primary", network.received),
      rate("sent", "arrow-up", "tertiary", network.sent),
    }),
    ui.column({ key = "graphs" }, {
      ui.graph({
        key = "received",
        width = width,
        height = above,
        values = histories.points(history.received, scale),
        color = "primary",
        lineWidth = LINE_WIDTH,
        fillOpacity = AREA,
      }),
      ui.box({ key = "line", width = width, height = 1, fill = "outline_variant" }),
      ui.graph({
        key = "sent",
        width = width,
        height = height - above,
        rotation = HALF_TURN,
        values = histories.reversed(histories.points(history.sent, scale)),
        color = "tertiary",
        lineWidth = LINE_WIDTH,
        fillOpacity = AREA,
      }),
    }),
  })
end

return table.freeze(M)
