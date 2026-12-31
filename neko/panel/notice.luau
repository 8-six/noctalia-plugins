--!strict
-- What went wrong and what to do about it, with the words of the program last and small.

local label = require("../shared/label.luau")
local room = require("../lib/room.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local GLYPH, PADDING, RADIUS, CLOSE = 16, 10, 6, 32
local COLOR = "error"

local M = {}

function M.draw(view: views.View, problem: room.Problem): UiNode
  local words = view.width - 2 * PADDING - GLYPH - CLOSE - 2 * style.GAP.icon

  return ui.row({
    key = "problem",
    width = view.width,
    padding = PADDING,
    gap = style.GAP.icon,
    radius = style.softened(RADIUS),
    fill = `{COLOR}/0.12`,
    border = `{COLOR}/0.4`,
    align = "start",
  }, {
    ui.glyph({ key = "glyph", name = "alert-triangle", size = GLYPH, color = COLOR }),
    ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`problem.{problem.cause}.title`), {
        key = "title",
        fontWeight = "semibold",
        color = COLOR,
        maxWidth = words,
        maxLines = 2,
      }),
      label.quiet(noctalia.tr(`problem.{problem.cause}.advice`), {
        key = "advice",
        color = "on_surface",
        maxWidth = words,
        maxLines = 4,
      }),
      label.quiet(
        problem.line,
        { key = "line", fontSize = style.TYPE.mini, maxWidth = words, maxLines = 4, visible = problem.line ~= "" }
      ),
    }),
    ui.button({
      key = "dismiss",
      glyph = "close",
      variant = "ghost",
      controlSize = "sm",
      tooltip = noctalia.tr("dismiss"),
      onClick = function()
        view.handlers.send("dismiss")
      end,
    }),
  })
end

return table.freeze(M)
