--!strict
-- What keeps the keys from working, and the button that helps.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local GLYPH, PADDING, RADIUS = 16, 10, 6
local COLOR = "error"

local M = {}

local function button(view: views.View): UiNode?
  local state = view.state
  local words = if state.problem
    then noctalia.tr("button.again")
    elseif state.git == "ok" and state.agent == "off" then noctalia.tr("button.app")
    else nil

  return if words
    then ui.button({
      key = "act",
      text = words,
      variant = "outline",
      controlSize = "sm",
      fontSize = style.TYPE.dense,
      onClick = function()
        view.handlers.send(if state.problem then "refresh" else "open_app")
      end,
    })
    else nil
end

function M.of(view: views.View): UiNode?
  local state = view.state
  local title = text.trouble(state)

  if title == nil then
    return nil
  end

  local problem = state.problem
  local cause = if state.git == "ok" then state.agent else `git_{state.git}`
  local detail = if problem then `{problem.file}: {problem.line}` else noctalia.tr(`trouble.{cause}_detail`)
  local room = view.width - 2 * PADDING - GLYPH - style.GAP.icon
  local words: { UiNode } = {
    label.value(title, { key = "title", fontWeight = "semibold", color = COLOR, maxWidth = room, maxLines = 2 }),
    label.quiet(detail, { key = "detail", color = "on_surface", maxWidth = room, maxLines = 4 }),
  }
  table.insert(words, button(view) :: any)

  return ui.row({
    key = "trouble",
    width = view.width,
    padding = PADDING,
    gap = style.GAP.icon,
    radius = style.softened(RADIUS),
    fill = style.tint(COLOR, 0.12),
    border = style.tint(COLOR, 0.4),
    align = "start",
  }, {
    ui.glyph({ key = "glyph", name = "alert-triangle", size = GLYPH, color = COLOR }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, words),
  })
end

return table.freeze(M)
