--!strict
-- A graph of the last minutes for each resource, all of the same size, and no list.

local bento = require("../shared/bento.luau")
local cards = require("./cards.luau")
local layout = require("./layout.luau")
local plot = require("./plot.luau")
local tile = require("./tile.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local WIDTH = 960 - 2 * tokens.PANEL_PADDING -- of the manifest
local COLUMNS = 2
local HEIGHT, ROWS = 120, 3 -- of a graph, and of its card on the grid
local RESOURCES = { "processor", "cores", "memory", "graphics", "network", "disks" }

local M = {}

-- A card without a pair takes the whole line.
local function usual(view: views.View, paint: cards.Paint): UiNode
  local list = cards.present(view, RESOURCES)
  local lines: { UiNode } = {}

  for first = 1, #list, COLUMNS do
    local count = math.min(#list - first + 1, COLUMNS)
    local width = (WIDTH - (count - 1) * layout.GAP) / count
    local nodes: { UiNode } = {}

    for i = 1, count do
      local id = list[first + i - 1]
      nodes[i] = paint(id, function()
        return plot.draw(id, view, width, plot.chrome() + HEIGHT)
      end)
    end

    table.insert(lines, ui.row({ key = `line{first}`, gap = layout.GAP }, nodes))
  end

  return ui.column({ key = "graphs", width = WIDTH, gap = layout.GAP }, lines)
end

local function start(view: views.View): bento.Places
  local list = cards.present(view, RESOURCES)
  local places: bento.Places = {}

  for i, id in list do
    local column, line = (i - 1) % COLUMNS, (i - 1) // COLUMNS
    local isAlone = i == #list and column == 0
    local w = if isAlone then bento.COLUMNS else bento.COLUMNS // COLUMNS
    places[id] = { x = column * w, y = line * ROWS, w = w, h = ROWS }
  end

  return places
end

function M.design(): cards.Design
  return {
    width = WIDTH,
    ids = RESOURCES,
    meters = { "disks" },
    height = function(view)
      local lines = math.ceil(#cards.present(view, RESOURCES) / COLUMNS)

      return lines * (plot.chrome() + HEIGHT + layout.GAP) - layout.GAP
    end,
    usual = usual,
    start = start,
    draw = function(id, view, size)
      local draw = if size.rows <= cards.TILE_ROWS and tile.has(id) then tile.draw else plot.draw
      return draw(id, view, size.width, size.height)
    end,
  }
end

return table.freeze(M)
