--!strict
-- A click picks a row, and a double click opens its details.

local clicks = require("../shared/clicks.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")

local rowClicks = clicks.new()

local M = {}

function M.click(self: selections.Selection, row: rows.Row)
  if clicks.isDouble(rowClicks, row.id, noctalia.nowMs()) then
    selections.details(self, row.id)
  else
    selections.pick(self, if self.picked == row.id then nil else row.id)
  end
end

return table.freeze(M)
