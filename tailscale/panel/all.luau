--!strict
-- The page with all devices. A long list has a field to search it.

local device = require("./device.luau")
local label = require("../shared/label.luau")
local network = require("../lib/network.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local SEARCH_FROM = 9 -- devices
local SEARCH_ROWS = 2 -- the height of the field, in rows

local M = {}

function M.draw(view: views.View, width: number, maxRows: number): UiNode
  local all = view.network.devices

  if #all < SEARCH_FROM then
    return device.list(all, view, width, maxRows)
  end

  local found = network.matching(all, view.query)

  return ui.column({ key = "search", gap = style.GAP.block, align = "stretch" }, {
    ui.input({
      key = "words",
      value = view.query,
      placeholder = noctalia.tr("devices.search"),
      controlSize = "sm",
      focus = true,
      onChange = view.handlers.search,
    }),
    if #found > 0
      then device.list(found, view, width, maxRows - SEARCH_ROWS)
      else label.quiet(
        noctalia.tr("devices.not_found", { query = view.query }),
        { key = "none", maxWidth = width }
      ),
  })
end

return table.freeze(M)
