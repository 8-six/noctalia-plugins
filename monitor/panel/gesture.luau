--!strict
-- What a click, a double click, a right click and Enter do with a row, as in the settings.

local menu = require("./menu.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")

type Row = rows.Row
export type Gesture = "click" | "double_click" | "right_click" | "enter"
type Click = { id: string, atMs: number }

local DOUBLE_MS = 400

local USUAL: { [string]: string } = {
  click = "select",
  double_click = "details",
  right_click = "menu",
  enter = "details",
}

local ACTIONS: { [string]: ((self: selections.Selection, row: Row) -> ())? } = {
  select = function(self, row)
    selections.pick(self, if self.picked == row.id then nil else row.id)
  end,
  details = function(self, row)
    selections.details(self, row.id)
  end,
  expand = function(self, row)
    if selections.canExpand(self, row) then
      selections.expand(self, row.id, not self.open[row.id])
    end
  end,
  finish = function(self, row)
    selections.confirmOrFinish(self, row, "TERM")
  end,
  force = function(self, row)
    selections.confirmOrFinish(self, row, "KILL")
  end,
  menu = menu.row,
}

local lastClick: Click? = nil

local M = {}

local function actionOf(gesture: Gesture): string
  return tostring(noctalia.getConfig(gesture) or USUAL[gesture])
end

function M.perform(self: selections.Selection, gesture: Gesture, row: Row)
  local action = ACTIONS[actionOf(gesture)]

  if action then
    action(self, row)
  end
end

-- The host only tells clicks, so two of them on a row in a short time are a double one.
function M.click(self: selections.Selection, row: Row)
  local now = noctalia.nowMs()
  local isDouble = lastClick ~= nil and lastClick.id == row.id and now - lastClick.atMs <= DOUBLE_MS

  if isDouble and actionOf("double_click") ~= "none" then
    lastClick = nil
    M.perform(self, "double_click", row)
    return
  end

  lastClick = { id = row.id, atMs = now }
  M.perform(self, "click", row)
end

return table.freeze(M)
