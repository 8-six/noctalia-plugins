--!strict
-- Words to click, for what matters less than a button.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

local RADIUS = 5

local M = {}

function M.draw(key: string, words: string, onClick: () -> ()): UiNode
  local node = ui.row({
    key = key,
    paddingH = style.GAP.icon,
    radius = style.softened(RADIUS),
    onClick = onClick,
  }, { label.quiet(words, { key = "words", color = style.color("primary") }) })

  return lit.on(key, node)
end

-- On a line of its own, with its words in line with what is above.
function M.below(key: string, words: string, onClick: () -> ()): UiNode
  return ui.row({ key = `{key}:line`, translateX = -style.GAP.icon }, { M.draw(key, words, onClick) })
end

return table.freeze(M)
