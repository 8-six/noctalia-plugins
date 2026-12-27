--!strict
-- [[panel]] The whole computer on one screen. The arrows pick a process, and Delete, pressed twice, ends it.

local client = require("./lib/client.luau")
local disks = require("./panel/disks.luau")
local graphics = require("./panel/graphics.luau")
local histories = require("./lib/history.luau")
local keys = require("./lib/keys.luau")
local layout = require("./panel/layout.luau")
local memory = require("./panel/memory.luau")
local network = require("./panel/network.luau")
local processes = require("./panel/processes.luau")
local processor = require("./panel/processor.luau")
local sample = require("./lib/sample.luau")
local selections = require("./panel/selection.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local NETWORK_HEIGHT = 102 -- of its graphs, with every other card there
local GRAPHICS_HEIGHT = 74 -- of the card with the gap above it

local isOpen = false
local draw: () -> ()
local selection = selections.new(function()
  draw()
end)

-- Fewer disks or no GPU leave more room for the graphs of the network, so that the column stays as tall as the list.
local function side(current: sample.Sample, history: histories.History): UiNode
  local room = style.text(NETWORK_HEIGHT) + disks.spareHeight(current.disks.mounts)

  if current.graphics == nil then
    room += style.text(GRAPHICS_HEIGHT)
  end

  local cards = { memory.draw(current.memory), network.draw(current.network, history, room) }

  if current.graphics then
    table.insert(cards, graphics.draw(current.graphics))
  end

  table.insert(cards, disks.draw(current.disks))

  return ui.column({ key = "side", width = layout.SIDE, height = layout.bodyHeight(), gap = layout.GAP }, cards)
end

local function message(key: string): UiNode
  return ui.column({ key = key, padding = style.GAP.group, align = "center" }, { text.quiet(noctalia.tr(key)) })
end

function draw()
  if not isOpen then
    return
  end

  local snapshot = client.snapshot()

  if snapshot == nil then
    panel.render(message("waiting"))
    return
  end

  local current = snapshot.sample

  if current == nil then
    panel.render(message("off"))
    return
  end

  local history = client.history()
  selections.refresh(selection)

  panel.render(ui.column({ key = "computer", width = layout.WIDTH, gap = layout.GAP }, {
    processor.draw(current.processor, history),
    ui.row({ key = "body", height = layout.bodyHeight(), gap = layout.GAP }, {
      side(current, history),
      processes.draw(selection, client.icons(), snapshot, current),
    }),
  }))
end

function onOpen()
  isOpen = true
  selections.reset(selection)
  client.setPanelOpen(true)
  style.follow()
  draw()
end

function onClose()
  isOpen = false
  client.setPanelOpen(false)
end

function onExit()
  client.setPanelOpen(false)
end

function onKey(chord: string, isPressed: boolean)
  if not isPressed then
    return
  end

  if chord == "Up" then
    selections.move(selection, -1)
  elseif chord == "Down" then
    selections.move(selection, 1)
  elseif chord == "Delete" then
    selections.confirmOrFinish(selection)
  end
end

function onConfigChanged()
  style.follow()
  draw()
end

noctalia.state.watch(keys.SNAPSHOT, draw)
