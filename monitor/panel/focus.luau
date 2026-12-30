--!strict
-- The list first, under one tile for each resource.

local bento = require("../shared/bento.luau")
local cards = require("./cards.luau")
local layout = require("./layout.luau")
local plot = require("./plot.luau")
local processes = require("./processes.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local tile = require("./tile.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local WIDTH = 960 - 2 * tokens.PANEL_PADDING -- of the manifest
local LIST_HEIGHT = 480
local LIST_ROWS = 7
local RESOURCES = { "processor", "memory", "graphics", "network", "disks" }

local M = {}

local function usual(selection: selections.Selection, view: views.View, paint: cards.Paint): UiNode
  local list = cards.present(view, RESOURCES)
  local width = (WIDTH - (#list - 1) * layout.GAP) / #list
  local nodes: { UiNode } = {}

  for i, id in list do
    nodes[i] = paint(id, function()
      return tile.draw(id, view, width, tile.height())
    end)
  end

  return ui.column({ key = "focus", width = WIDTH, gap = layout.GAP }, {
    ui.row({ key = "tiles", gap = layout.GAP }, nodes),
    paint("processes", function()
      return processes.draw(selection, view, WIDTH, style.text(LIST_HEIGHT))
    end),
  })
end

function M.design(selection: selections.Selection): cards.Design
  return {
    width = WIDTH,
    ids = { "processor", "memory", "graphics", "network", "disks", "processes" },
    meters = { "disks" },
    height = function()
      return tile.height() + layout.GAP + style.text(LIST_HEIGHT)
    end,
    usual = function(view, paint)
      return usual(selection, view, paint)
    end,
    start = function(view)
      local places = bento.line(cards.present(view, RESOURCES), cards.TILE_ROWS)
      places.processes = { x = 0, y = cards.TILE_ROWS, w = bento.COLUMNS, h = LIST_ROWS }

      return places
    end,
    draw = function(id, view, size)
      if id == "processes" then
        return processes.draw(selection, view, size.width, size.height)
      end

      local draw = if size.rows <= cards.TILE_ROWS then tile.draw else plot.draw
      return draw(id, view, size.width, size.height)
    end,
  }
end

return table.freeze(M)
