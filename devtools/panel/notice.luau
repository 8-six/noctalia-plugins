--!strict
-- What went wrong and what to do about it, with the words of the program last and small.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local GLYPH, PADDING, RADIUS, BUTTONS = 16, 10, 6, 150
local COLOR = "error"

local M = {}

function M.draw(view: views.View, problem: sessions.Problem): UiNode
  local words = view.width - 2 * PADDING - GLYPH - BUTTONS - 2 * style.GAP.icon
  local tool = problem.tool
  local children: { UiNode } = {
    ui.glyph({ key = "glyph", name = "alert-triangle", size = GLYPH, color = COLOR }),
    ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
      label.value(noctalia.tr(`problem.{problem.cause}.title`, { tool = tool or "" }), {
        key = "title",
        fontWeight = "semibold",
        color = COLOR,
        maxWidth = words,
      }),
      label.quiet(noctalia.tr(`problem.{problem.cause}.advice`), {
        key = "advice",
        color = "on_surface",
        maxWidth = words,
        maxLines = 2,
      }),
      label.quiet(problem.line, {
        key = "line",
        fontSize = style.TYPE.mini,
        maxWidth = words,
        maxLines = 2,
        visible = problem.line ~= "",
      }),
    }),
    kit.space(),
  }

  if tool and problem.cause == "missing" then
    table.insert(
      children,
      kit.button({
        key = "tool",
        text = noctalia.tr("tools.get"),
        onClick = function()
          view.send("dismiss")
          view.openTool(tool)
        end,
      })
    )
  end

  table.insert(
    children,
    kit.button({
      key = "dismiss",
      glyph = "x",
      variant = "ghost",
      tooltip = noctalia.tr("dismiss"),
      onClick = function()
        view.send("dismiss")
      end,
    })
  )

  return ui.row({
    key = "problem",
    width = view.width,
    padding = PADDING,
    gap = style.GAP.icon,
    radius = style.softened(RADIUS),
    fill = `{COLOR}/0.12`,
    border = `{COLOR}/0.4`,
    align = "start",
  }, children)
end

return table.freeze(M)
