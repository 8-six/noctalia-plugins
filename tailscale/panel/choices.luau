--!strict
-- The page with the choices of Tailscale itself, which are seldom changed.

local accounts = require("./accounts.luau")
local client = require("../lib/client.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local network = require("../lib/network.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local SWITCH = 40

local M = {}

local function choice(view: views.View, op: client.Op, isOn: boolean, width: number): UiNode
  local current = view.network
  local room = width - SWITCH - style.GAP.block

  return ui.row({ key = op, gap = style.GAP.block, align = "center" }, {
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`choices.{op}.title`), { key = "title", maxWidth = room }),
      label.quiet(noctalia.tr(`choices.{op}.detail`), { key = "detail", maxWidth = room, maxLines = 2 }),
    }),
    ui.toggle({
      key = "switch",
      checked = if current.busy == op then current.busyValue == "true" else isOn,
      enabled = current.busy == nil,
      onChange = function(value)
        view.handlers.send(op, value)
      end,
    }),
  })
end

local function card(view: views.View, prefs: network.Prefs): UiNode
  local width = style.inside(view.width)

  return style.card("choices", {
    choice(view, "accept_dns", prefs.acceptsDns, width),
    ui.separator({ key = "line1" }),
    choice(view, "accept_routes", prefs.acceptsRoutes, width),
    ui.separator({ key = "line2" }),
    choice(view, "allow_lan", prefs.allowsLan, width),
    ui.separator({ key = "line3" }),
    choice(view, "block_incoming", prefs.blocksIncoming, width),
  })
end

function M.page(view: views.View, prefs: network.Prefs): { UiNode }
  local children = {
    header.page(noctalia.tr("choices.title"), function()
      view.handlers.show(nil)
    end),
    card(view, prefs),
  }
  table.insert(children, accounts.draw(view) :: any)

  return children
end

return table.freeze(M)
