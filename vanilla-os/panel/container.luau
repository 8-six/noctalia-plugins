--!strict
-- The packages in VSO's container, with one button that updates them.

local container = require("../lib/container.luau")
local line = require("./line.luau")
local motion = require("./motion.luau")
local spinner = require("./spinner.luau")
local text = require("../ui/text.luau")

local M = {}

function M.draw(current: container.Container?, state: motion.Motion, width: number, onUpdate: () -> ()): UiNode?
  if current == nil then
    return nil
  end

  local hasFailed = current.result == "failed" and not current.isUpdating

  return line.draw({
    key = "container",
    badge = if hasFailed
      then line.glyph("terminal-2", "error_container", "on_error_container")
      else line.glyph("terminal-2"),
    title = noctalia.tr("container.title"),
    detail = text.packages(current),
    isError = hasFailed,
    trailing = if current.isUpdating
      then spinner.draw(state)
      else ui.button({
        key = "update",
        glyph = "download",
        variant = "ghost",
        controlSize = "sm",
        tooltip = noctalia.tr("container.update_all"),
        onClick = onUpdate,
      }),
  }, width)
end

return table.freeze(M)
