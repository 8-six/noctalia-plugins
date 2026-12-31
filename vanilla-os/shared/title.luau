--!strict
-- The first line of a card: what it is about, and what goes with it at the end.

local label = require("./label.luau")
local shell = require("./shell.luau")
local tokens = require("./tokens.luau")

local HEIGHT = 18

local M = {}

-- `maxWidth` is of the words, for when the ending would not fit beside large ones.
function M.draw(words: string, ending: { UiNode }?, maxWidth: number?): UiNode
  local children = {
    label.value(words, { key = "words", fontWeight = "semibold", maxWidth = maxWidth }),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if ending then
    table.move(ending, 1, #ending, #children + 1, children)
  end

  return ui.row({
    key = "title",
    gap = tokens.SPACE.md,
    align = "center",
    minHeight = shell.text(HEIGHT),
  }, children)
end

return table.freeze(M)
