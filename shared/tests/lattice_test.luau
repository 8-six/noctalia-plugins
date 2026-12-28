--!strict
-- The marks of the free cells, and none under a card.

local testing = require("../../.tools/testing.luau")

local bento = require("../bento.luau")
local lattice = require("../lattice.luau")

local check = testing.check

local function count(lines: { lattice.Line }): { number }
  local crosses, across, down = 0, 0, 0

  for _, line in lines do
    crosses += #line.crosses
    across += #line.across
    down += #line.down
  end

  return { crosses, across, down }
end

local COLUMNS = bento.COLUMNS
local free = lattice.lines({}, 3)
check("a free grid is marked everywhere but on its edges", count(free), {
  2 * (COLUMNS - 1),
  2 * COLUMNS,
  3 * (COLUMNS - 1),
})
check("its first row has nothing above", { #free[1].crosses, #free[1].across }, { 0, 0 })

local full = lattice.lines({ a = { x = 0, y = 0, w = COLUMNS, h = 3 } }, 3)
check("a card hides the marks under it", count(full), { 0, 0, 0 })

local half = lattice.lines({ a = { x = 0, y = 0, w = 2, h = 2 } }, 2)
check("the marks around a card stay", { half[2].crosses[1], half[2].across[1], half[2].down[1] }, { 2, 2, 2 })

testing.finish()
