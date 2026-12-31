--!strict
-- Words to click, for what matters less than a button.

local label = require("./label.luau")
local lit = require("./lit.luau")
local shell = require("./shell.luau")

local PADDING, RADIUS = 6, 5

local M = {}

function M.draw(key: string, words: string, onClick: () -> (), color: string?): UiNode
  local node = ui.row({
    key = key,
    paddingH = PADDING,
    radius = shell.softened(RADIUS),
    onClick = onClick,
  }, { label.quiet(words, { key = "words", color = color or "primary" }) })

  return lit.on(key, node)
end

return table.freeze(M)
