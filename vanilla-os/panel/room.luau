--!strict
-- What fits on the screen. A script cannot measure what it draws, so the height is worked out from
-- what the panel took at two text scales, rounded up.

local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")

-- With `scrollHeight` the panel scrolls as a whole and the list of apps does not.
export type Room = { appRows: number, scrollHeight: number? }

local ROWS, LEAST_ROWS = 6, 3
local ROW = style.CONTROL.sm + style.SPACE.xs
local OUTSIDE = 80 -- the bar, the margin at the other end and the panel's padding
local HEADER, BAND, UPDATES, VERSIONS = 32, 77, 140, 95 -- the card of updates with its line for the system
local LINE_OF_CARD = 57
local QUESTION, FAILURE = 58, 48 -- what they add to the band
local PAGE, LINE, LETTERS = 420, 18, 40 -- the page with one line for each value, and a line of it
local GROWTH = 0.85 -- of the words' share, for each 1 of text scale over 1

local M = {}

local function listHeight(count: number, rows: number): number
  if count == 0 then
    return 0
  end

  return style.SPACE.sm + ROW * (if count > rows then rows + 0.5 else count)
end

local function fixedHeight(phase: snapshot.Phase, lines: number, hasQuestion: boolean): number
  local total = HEADER + BAND + UPDATES + VERSIONS + lines * LINE_OF_CARD

  if phase == "failed" then
    total += FAILURE
  end

  if hasQuestion or phase == "previous" then
    total += QUESTION
  end

  return total * (1 + GROWTH * (style.textScale() - 1)) + 3 * style.GAP.block
end

function M.of(
  phase: snapshot.Phase,
  apps: flatpak.Apps?,
  packages: container.Container?,
  isListOpen: boolean,
  hasQuestion: boolean
): Room
  local room = style.screenHeight() - OUTSIDE
  local fixed = fixedHeight(phase, (if apps then 1 else 0) + (if packages then 1 else 0), hasQuestion)
  local count = if apps and isListOpen then #apps.list else 0

  for rows = ROWS, LEAST_ROWS, -1 do
    if fixed + listHeight(count, rows) <= room then
      return { appRows = rows, scrollHeight = nil }
    end
  end

  return { appRows = math.huge, scrollHeight = room }
end

-- The same for the page of details, whose values can take many lines.
function M.ofPage(system: snapshot.System?): Room
  local room = style.screenHeight() - OUTSIDE
  local scale = style.textScale()
  local height = PAGE * (1 + GROWTH * (scale - 1))

  if system then
    for _, value in { system.arguments, table.concat(system.added, ", "), table.concat(system.removed, ", ") } do
      height += #value * scale // LETTERS * LINE * scale
    end
  end

  return { appRows = ROWS, scrollHeight = if height > room then room else nil }
end

return table.freeze(M)
