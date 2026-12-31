--!strict
-- The file on its way to a device, or the one that got there.

local label = require("../shared/label.luau")
local network = require("../lib/network.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local GLYPH, BUTTON = 18, 84

local M = {}

function M.draw(view: views.View, transfer: network.Transfer): UiNode
  local width = style.inside(view.width) - GLYPH - BUTTON - 2 * style.GAP.block
  local isSent = transfer.isSent

  return style.card("transfer", {
    ui.row({ key = "line", gap = style.GAP.block, align = "center" }, {
      ui.glyph({
        key = "glyph",
        name = if isSent then "circle-check" else "send",
        size = GLYPH,
        color = if isSent then style.ON else "primary",
      }),
      ui.column({ key = "words", width = width, gap = style.GAP.mark, align = "start" }, {
        label.value(noctalia.tr(if isSent then "send.done" else "send.running"), {
          key = "title",
          fontWeight = "semibold",
          maxWidth = width,
        }),
        label.quiet(noctalia.tr("send.what", { file = transfer.file, name = transfer.device }), {
          key = "what",
          maxWidth = width,
        }),
      }),
      ui.button({
        key = "act",
        width = BUTTON,
        text = noctalia.tr(if isSent then "close" else "cancel"),
        variant = "outline",
        controlSize = "sm",
        fontSize = style.TYPE.dense,
        contentAlign = "center",
        onClick = function()
          view.handlers.send(if isSent then "dismiss" else "cancel")
        end,
      }),
    }),
  })
end

return table.freeze(M)
