--!strict
-- The whole computer: the processor over everything, the other resources at the side and the list.

local bento = require("../shared/bento.luau")
local cards = require("./cards.luau")
local disks = require("./disks.luau")
local graphics = require("./graphics.luau")
local layout = require("./layout.luau")
local memory = require("./memory.luau")
local network = require("./network.luau")
local plot = require("./plot.luau")
local processes = require("./processes.luau")
local processor = require("./processor.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local tile = require("./tile.luau")
local views = require("./view.luau")

local NETWORK_HEIGHT = 78 -- of its graphs, with every other card there
local GRAPHICS_HEIGHT = 74 -- of the card with the gap above it
local DISKS_HEIGHT = 94 -- of the card without its lines, with the gap above it
local TOP_ROWS, BODY_ROWS, SIDE_COLUMNS = 4, 8, 4
local RESOURCES = { "memory", "network", "graphics", "disks" } -- at the side
local TILE_COLUMNS = 3 -- up to this width, a low card is a tile

local M = {}

-- What the others leave of the column. The graphs of the network, or of the memory without it, are as tall as `room`.
local function disksHeight(view: views.View, room: number): number
  local taken = memory.height() + layout.GAP + room + network.chrome()

  if view.current.graphics then
    taken += layout.GAP + graphics.height()
  end

  return layout.bodyHeight() - taken - layout.GAP
end

-- What is missing leaves more room for the graphs of the network, or for one of the memory without it, so that the column
-- stays as tall as the list.
local function side(view: views.View, paint: cards.Paint): UiNode
  local current, history = view.current, view.history
  local room = style.text(NETWORK_HEIGHT)
  local nodes: { UiNode } = {}

  if current.graphics == nil then
    room += style.text(GRAPHICS_HEIGHT)
  end

  room += if view.hasDisks
    then disks.spareHeight(current.disks.mounts)
    else disks.spareHeight({}) + style.text(DISKS_HEIGHT)

  if view.hasNetwork then
    local memoryCard = paint("memory", function()
      return memory.draw(current.memory, history, layout.SIDE, memory.height())
    end)
    table.insert(nodes, memoryCard)
    local networkCard = paint("network", function()
      return network.draw(current.network, history, layout.SIDE, room + network.chrome())
    end)
    table.insert(nodes, networkCard)
  else
    local height = memory.height() + layout.GAP + room + network.chrome()
    local memoryCard = paint("memory", function()
      return memory.draw(current.memory, history, layout.SIDE, height)
    end)
    table.insert(nodes, memoryCard)
  end

  local video = current.graphics

  if video then
    local graphicsCard = paint("graphics", function()
      return graphics.draw(video, history, layout.SIDE, graphics.height())
    end)
    table.insert(nodes, graphicsCard)
  end

  if view.hasDisks then
    local disksCard = paint("disks", function()
      return plot.draw("disks", view, layout.SIDE, disksHeight(view, room))
    end)
    table.insert(nodes, disksCard)
  end

  return ui.column({ key = "side", width = layout.SIDE, height = layout.bodyHeight(), gap = layout.GAP }, nodes)
end

local function usual(selection: selections.Selection, view: views.View, paint: cards.Paint): UiNode
  local current = view.current
  local top = processor.height(#current.processor.cores)

  return ui.column({ key = "console", width = layout.WIDTH, gap = layout.GAP }, {
    paint("processor", function()
      return processor.draw(current.processor, view.history, layout.WIDTH, top)
    end),
    ui.row({ key = "body", height = layout.bodyHeight(), gap = layout.GAP }, {
      side(view, paint),
      paint("processes", function()
        return processes.draw(selection, view, layout.MAIN, layout.bodyHeight())
      end),
    }),
  })
end

local function start(view: views.View): bento.Places
  local list = cards.present(view, RESOURCES)
  local places: bento.Places = {
    processor = { x = 0, y = 0, w = bento.COLUMNS, h = TOP_ROWS },
    processes = { x = SIDE_COLUMNS, y = TOP_ROWS, w = bento.COLUMNS - SIDE_COLUMNS, h = BODY_ROWS },
  }
  local y = TOP_ROWS

  for i, id in list do
    local h = BODY_ROWS // #list + (if i <= BODY_ROWS % #list then 1 else 0)
    places[id] = { x = 0, y = y, w = SIDE_COLUMNS, h = h }
    y += h
  end

  return places
end

local function draw(selection: selections.Selection, id: string, view: views.View, size: cards.Size): UiNode
  local current, history = view.current, view.history
  local width, height = size.width, size.height

  if id == "processes" then
    return processes.draw(selection, view, width, height)
  end

  local unit = (layout.WIDTH + layout.GAP) / bento.COLUMNS
  local isTile = size.rows <= cards.TILE_ROWS and (id == "processor" or width < TILE_COLUMNS * unit)

  if isTile then
    return tile.draw(id, view, width, height)
  elseif id == "processor" then
    return processor.draw(current.processor, history, width, height)
  elseif id == "memory" then
    return memory.draw(current.memory, history, width, height)
  elseif id == "network" then
    return network.draw(current.network, history, width, height)
  elseif id == "disks" then
    return plot.draw(id, view, width, height)
  end

  return graphics.draw(current.graphics or {}, history, width, height)
end

function M.design(selection: selections.Selection): cards.Design
  return {
    width = layout.WIDTH,
    ids = { "processor", "memory", "network", "graphics", "disks", "processes" },
    meters = { "processor", "memory", "graphics", "disks" },
    height = function(view)
      return processor.height(#view.current.processor.cores) + layout.GAP + layout.bodyHeight()
    end,
    usual = function(view, paint)
      return usual(selection, view, paint)
    end,
    start = start,
    draw = function(id, view, size)
      return draw(selection, id, view, size)
    end,
  }
end

return table.freeze(M)
