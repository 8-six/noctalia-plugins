--!strict
-- The first line of a card: what it is about, and its numbers at the end.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")

local HEIGHT = 18
local TITLE, NUMBER = 72, 80 -- room for the words and for one number, on average

local M = {}

function M.height(): number
  return style.text(HEIGHT)
end

-- In a card of its own size, `room` is the width of the line: the numbers that do not fit go, from the first.
function M.draw(title: string, numbers: { UiNode }, room: number?): UiNode
  local first, most = 1, nil

  if room then
    first = math.max(1, #numbers + 1 - math.max(0, (room - style.text(TITLE)) // style.text(NUMBER)))
    most = room
  end

  local children = {
    label.value(title, { fontWeight = "semibold", maxWidth = most }),
    ui.spacer({ flexGrow = 1 }),
  }
  table.move(numbers, first, #numbers, #children + 1, children)

  return ui.row({ key = "title", gap = style.SPACE.md, align = "center", height = M.height() }, children)
end

return table.freeze(M)
