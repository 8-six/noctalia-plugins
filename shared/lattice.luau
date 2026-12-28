--!strict
-- Which marks show the free cells of the grid. Those between two cells of cards would only shine through them.

local bento = require("./bento.luau")

-- The marks on the line above a row of cells, and those between the cells of that row.
export type Line = {
  crosses: { number }, -- columns whose top-left corner has one
  across: { number }, -- columns with a line above
  down: { number }, -- columns with a line to the left
}

local HERE, ABOVE = { x = 0, y = 0 }, { x = 0, y = -1 }
local BEFORE, ACROSS = { x = -1, y = 0 }, { x = -1, y = -1 }

local M = {}

local function takenCells(places: bento.Places): { [number]: boolean? }
  local isTaken: { [number]: boolean? } = {}

  for _, place in places do
    for y = place.y, place.y + place.h - 1 do
      for x = place.x, place.x + place.w - 1 do
        isTaken[y * bento.COLUMNS + x] = true
      end
    end
  end

  return isTaken
end

-- The columns from `first` on where one of the cells is free: each is told as the way to it from the column.
local function columnsWhere(
  isTaken: { [number]: boolean? },
  first: number,
  y: number,
  around: { { x: number, y: number } }
): { number }
  local columns: { number } = {}

  for x = first, bento.COLUMNS - 1 do
    for _, way in around do
      if not isTaken[(y + way.y) * bento.COLUMNS + x + way.x] then
        table.insert(columns, x)
        break
      end
    end
  end

  return columns
end

-- One line per row of cells. The outer edges have no marks.
function M.lines(places: bento.Places, rows: number): { Line }
  local isTaken = takenCells(places)
  local lines: { Line } = {}

  for y = 0, rows - 1 do
    lines[y + 1] = {
      crosses = if y > 0 then columnsWhere(isTaken, 1, y, { HERE, ABOVE, BEFORE, ACROSS }) else {},
      across = if y > 0 then columnsWhere(isTaken, 0, y, { HERE, ABOVE }) else {},
      down = columnsWhere(isTaken, 1, y, { HERE, BEFORE }),
    }
  end

  return lines
end

return table.freeze(M)
