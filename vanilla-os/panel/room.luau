--!strict
-- What fits on the screen. A script cannot measure what it draws, so the height is worked out from
-- what the panel took at two text scales, rounded up.

local areas = require("./areas.luau")
local console = require("./console.luau")
local screen = require("../shared/screen.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")

local OUTSIDE = 80 -- the bar, the margin at the other end and the panel's padding
local PAGE, LINE, LETTERS = 420, 18, 40 -- the page with one line for each value, and a line of it
local CARDS = 370 -- all the cards at rest
local ROW, OPEN_ROWS = 38, 5.5 -- of an area that is open
local BAND, FAILURE = 150, 90 -- what they add
-- What the progress adds, without the log below the steps.
local PROGRESS: { [style.Progress]: number } = { steps = 215, console = 250, gauges = 235 }
local LOG_ROWS = 9
local GROWTH = 0.85 -- of the words' share, for each 1 of text scale over 1

local M = {}

function M.height(): number
  return screen.size(style.uiScale()).height - OUTSIDE
end

-- The height to scroll in, or nil when the cards fit.
function M.ofCards(view: areas.View, hasQuestion: boolean): number?
  local phase = view.data.current.phase
  local height = CARDS
  local rows = 0

  if view.opened == "containers" then
    rows = #view.data.containers
  elseif view.opened == "apps" and view.data.apps then
    rows = #view.data.apps.list
  end

  height += ROW * math.min(rows, OPEN_ROWS)
  height += if hasQuestion or phase == "previous" then BAND else 0
  height += if phase == "failed" then FAILURE else 0

  if view.told.system and (snapshot.isBusy(phase) or phase == "ready" or phase == "failed") then
    height += PROGRESS[style.progress()]
    height += if view.isLogOpen then console.height(LOG_ROWS) else 0
  end

  height *= 1 + GROWTH * (style.textScale() - 1)

  return if height > M.height() then M.height() else nil
end

-- The same for the page of details, whose values can take many lines.
function M.ofPage(system: snapshot.System?): number?
  local scale = style.textScale()
  local height = PAGE * (1 + GROWTH * (scale - 1))

  if system then
    for _, value in { system.arguments, table.concat(system.added, ", "), table.concat(system.removed, ", ") } do
      height += #value * scale // LETTERS * LINE * scale
    end
  end

  return if height > M.height() then M.height() else nil
end

return table.freeze(M)
