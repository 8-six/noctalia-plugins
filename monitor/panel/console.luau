--!strict
-- The whole computer: the processor over everything, the other resources at the side and the list.

local disks = require("./disks.luau")
local graphics = require("./graphics.luau")
local layout = require("./layout.luau")
local memory = require("./memory.luau")
local network = require("./network.luau")
local processes = require("./processes.luau")
local processor = require("./processor.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")
local views = require("./view.luau")

local NETWORK_HEIGHT = 102 -- of its graphs, with every other card there
local GRAPHICS_HEIGHT = 74 -- of the card with the gap above it
local DISKS_HEIGHT = 70 -- of the card without its lines, with the gap above it

local M = {}

-- What is missing leaves more room for the graphs of the network, or for one of the memory without it, so that the column
-- stays as tall as the list.
local function side(view: views.View): UiNode
  local current = view.current
  local room = style.text(NETWORK_HEIGHT)
  local cards: { UiNode } = {}

  if current.graphics == nil then
    room += style.text(GRAPHICS_HEIGHT)
  end

  room += if view.hasDisks
    then disks.spareHeight(current.disks.mounts)
    else disks.spareHeight({}) + style.text(DISKS_HEIGHT)

  if not view.hasNetwork then
    local chrome = 2 * style.GAP.card + title.height() + layout.GAP + 1
    table.insert(cards, memory.draw(current.memory, view.history, room + chrome))
  else
    table.insert(cards, memory.draw(current.memory, view.history))
    table.insert(cards, network.draw(current.network, view.history, layout.SIDE, room))
  end

  if current.graphics then
    table.insert(cards, graphics.draw(current.graphics))
  end

  if view.hasDisks then
    table.insert(cards, disks.draw(current.disks))
  end

  return ui.column({ key = "side", width = layout.SIDE, height = layout.bodyHeight(), gap = layout.GAP }, cards)
end

function M.draw(selection: selections.Selection, view: views.View): UiNode
  selections.refresh(selection)

  return ui.column({ key = "console", width = layout.WIDTH, gap = layout.GAP }, {
    processor.draw(view.current.processor, view.history),
    ui.row({ key = "body", height = layout.bodyHeight(), gap = layout.GAP }, {
      side(view),
      processes.draw(selection, view, layout.MAIN, layout.bodyHeight()),
    }),
  })
end

return table.freeze(M)
