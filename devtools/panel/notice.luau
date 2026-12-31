--!strict
-- What went wrong and what to do about it, with the words of the program last and small.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local COLOR = "error"

local M = {}

function M.draw(view: views.View, problem: sessions.Problem): views.Part
  local width, tool = view.width, problem.tool
  local buttons: { UiNode } = {}

  if tool and problem.cause == "missing" then
    buttons[1] = kit.button({
      key = "tool",
      text = noctalia.tr("tools.get"),
      onClick = function()
        view.send("dismiss")
        view.openTool(tool)
      end,
    })
  end

  table.insert(
    buttons,
    kit.icon("dismiss", "x", noctalia.tr("dismiss"), function()
      view.send("dismiss")
    end)
  )

  return {
    key = "problem",
    accent = COLOR,
    children = {
      kit.row("top", {
        label.value(noctalia.tr(`problem.{problem.cause}.title`, { tool = tool or "" }), {
          key = "title",
          fontWeight = "semibold",
          color = COLOR,
          maxWidth = width - #buttons * style.CONTROL.lg,
        }),
        kit.space(),
        table.unpack(buttons),
      }),
      label.quiet(noctalia.tr(`problem.{problem.cause}.advice`), {
        key = "advice",
        color = "on_surface",
        maxWidth = width,
        maxLines = 2,
      }),
      label.quiet(problem.line, {
        key = "line",
        fontFamily = style.FONT,
        fontSize = style.TYPE.mini,
        maxWidth = width,
        maxLines = 2,
        visible = problem.line ~= "",
      }),
    },
    gap = style.GAP.mark,
  }
end

return table.freeze(M)
