--!strict
-- What fits on the screen. A script cannot measure what it draws, so the height is worked out from
-- what the panel took at two text scales, rounded up.

local checklist = require("./checklist.luau")
local screen = require("../shared/screen.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")

-- With `scrollHeight` the panel scrolls as a whole and the list of updates does not.
export type Room = { rows: number, scrollHeight: number? }

local ROWS, LEAST_ROWS = 8, 3
local OUTSIDE = 80 -- the bar, the margin at the other end and the panel's padding
local HEADER, STEPS, BAND, UPDATES, VERSION = 32, 134, 77, 98, 32 -- the card of updates without its lines
local QUESTION, FAILURE = 58, 48 -- what they add to the band
local PAGE, LINE, LETTERS = 420, 18, 40 -- the page with one line for each value, and a line of it
local GROWTH = 0.85 -- of the words' share, for each 1 of text scale over 1

local M = {}

local function fixedHeight(phase: snapshot.Phase, hasSteps: boolean, hasQuestion: boolean): number
  local total = HEADER + (if hasSteps then STEPS else BAND) + UPDATES + VERSION

  if phase == "failed" then
    total += FAILURE
  end

  if hasQuestion or phase == "previous" then
    total += QUESTION
  end

  return total * (1 + GROWTH * (style.textScale() - 1)) + 3 * style.GAP.block
end

function M.of(data: checklist.Data, hasSteps: boolean, hasQuestion: boolean): Room
  local room = screen.size(style.uiScale()).height - OUTSIDE
  local fixed = fixedHeight(data.current.phase, hasSteps, hasQuestion)
  local count = checklist.count(data)

  for rows = ROWS, LEAST_ROWS, -1 do
    if fixed + checklist.PITCH * (if count > rows then rows + 0.5 else count) <= room then
      return { rows = rows, scrollHeight = nil }
    end
  end

  return { rows = math.huge, scrollHeight = room }
end

-- The same for the page of details, whose values can take many lines.
function M.ofPage(system: snapshot.System?): Room
  local room = screen.size(style.uiScale()).height - OUTSIDE
  local scale = style.textScale()
  local height = PAGE * (1 + GROWTH * (scale - 1))

  if system then
    for _, value in { system.arguments, table.concat(system.added, ", "), table.concat(system.removed, ", ") } do
      height += #value * scale // LETTERS * LINE * scale
    end
  end

  return { rows = ROWS, scrollHeight = if height > room then room else nil }
end

return table.freeze(M)
