--!strict
-- The keys of the grid and of the details, by the chords in `capture_keys` of the manifest.

local board = require("../shared/board.luau")
local cardView = require("./card.luau")
local context = require("./context.luau")
local cursors = require("../shared/cursor.luau")
local grid = require("./grid.luau")

local BACK: { [string]: boolean? } = { ["alt+Left"] = true, ["ctrl+i"] = true }

local M = {}

local function move(self: context.Panel, direction: cursors.Direction)
  local id = cursors.next(self.places, self.cursor, direction)
  self.cursor = id

  if id then
    context.scrollTo(self, id)
  end
end

local function press(self: context.Panel, chord: string, actions: cardView.Actions)
  local direction = cursors.direction(chord)
  local card = context.findCard(self, self.cursor)

  if direction then
    move(self, direction)
  elseif chord == "ctrl+e" and not grid.isEmpty(self) then
    board.toggle(self.board)
  elseif card == nil then
    return
  elseif chord == "ctrl+i" and not self.board.isArranging then
    actions.open(card)
  elseif chord == "ctrl+k" and self.board.isArranging then
    actions.edit(card)
  elseif chord == "Delete" and self.board.isArranging then
    self.cursor = nil
    actions.delete(card)
  end
end

function M.press(self: context.Panel, chord: string, actions: cardView.Actions)
  if noctalia.getConfig("shortcuts") == false then
    return
  elseif self.view == "grid" then
    press(self, chord, actions)
    context.invalidate(self)
  elseif self.view == "detail" and BACK[chord] then
    context.go(self, "grid")
  end
end

return table.freeze(M)
