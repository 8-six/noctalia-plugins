--!strict
-- How an update goes: the step under way in one line with its numbers, and the log always in sight below.

local console = require("./console.luau")
local label = require("../shared/label.luau")
local snapshot = require("../lib/snapshot.luau")
local stages = require("./stages.luau")
local style = require("../ui/style.luau")

local BAR = 6
local ROWS, ENDED_ROWS = 9, 6
local PERCENT_WIDTH = 74

local M = {}

function M.draw(view: stages.View): { UiNode }
  local isBusy = snapshot.isBusy(view.phase)
  local step = view.system.step
  local endingWidth = style.text(PERCENT_WIDTH)
  local nodes = { stages.segments(view, view.width, BAR) }

  if view.phase ~= "ready" then
    table.insert(
      nodes,
      ui.row({ key = "now", align = "center" }, {
        label.value(`{stages.stepOf(view)} · {stages.name(view, step)}`, {
          key = "step",
          flexGrow = 1,
          maxWidth = view.width - endingWidth,
        }),
        label.cell(
          endingWidth,
          "end",
          label.value(stages.percent(view) or stages.time(view, step), { key = "percent", fontWeight = "semibold" })
        ),
      })
    )
  end

  if isBusy then
    table.insert(nodes, stages.numbersLine(view, view.width) :: any)
  end

  table.insert(nodes, console.draw("log", view.system.lines, view.width, if isBusy then ROWS else ENDED_ROWS))

  return nodes
end

return table.freeze(M)
