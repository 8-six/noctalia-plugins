--!strict
-- What clicks, drags and the legend do to a chart.

local testing = require("../../.tools/testing.luau")

local interaction = require("../lib/interaction.luau")

local check = testing.check

local draws = 0
local zooms: { { number } } = {}
local state = interaction.new()

local events = interaction.events(state, {
  onChange = function()
    draws += 1
  end,
  canPick = true,
  onZoom = function(from, to)
    table.insert(zooms, { from, to })
  end,
})

events.onPoint(4, 0.5)
events.onPoint(4, 0.5)
check("the same place draws once", draws, 1)

local onPick = events.onPick
local onBrush, onBrushEnd = events.onBrush, events.onBrushEnd

if onPick and onBrush and onBrushEnd then
  onPick(4)
  check("a click pins", state.pin, 4)
  onPick(4)
  check("a second one releases", state.pin, nil)

  onBrush(9)
  onBrush(3)
  check("a range is live while it is dragged", { state.from, state.to }, { 9, 3 })
  onBrushEnd()
  check("released, it zooms in order", zooms, { { 3, 9 } })
  check("and is forgotten", state.from, nil)
  onBrush(5)
  onBrushEnd()
  check("a slip does not zoom", #zooms, 1)
else
  check("the handlers exist", false, true)
end

events.onFocus(2)
check("the legend isolates a series", state.focus, 2)
events.onFocus(2)
check("and shows them all again", state.focus, nil)

events.onSort(1)
check("a column sorts from the top", state.sort, { column = 1, isDescending = true })
events.onSort(1)
check("then from the bottom", state.sort, { column = 1, isDescending = false })
events.onSort(1)
check("then not at all", state.sort, nil)

events.onPoint(7, 0.2)
interaction.leave(state)
check("leaving forgets the pointer", state.column, nil)

local passive = interaction.events(interaction.new(), { onChange = function() end, canPick = false })
check("without picking, the click is left to the card", passive.onPick, nil)
check("without zoom, nothing is dragged", passive.onBrush, nil)

local model: any = { fromMs = 1000, toMs = 2000, buckets = 11 }
check("the moment of a sample", interaction.momentAt(model, 5), 1500)
check("the sample of a moment", interaction.columnAt(model, 1540), 5)
check("outside there is none", interaction.columnAt(model, 2500), nil)

testing.finish()
