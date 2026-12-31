--!strict
-- What went wrong and what to do about it, in a box of its own color. The program's own words come last and small.

local label = require("../shared/label.luau")
local network = require("../lib/network.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

export type Notice = { key: string, title: string, detail: string, line: string?, button: UiNode? }

local GLYPH, PADDING, RADIUS = 16, 10, 6
local MAX_LINES = 5
local COLOR = "error"
local FILL, BORDER = 0.12, 0.4 -- of the color

local M = {}

function M.draw(notice: Notice, width: number): UiNode
  local room = width - 2 * PADDING - GLYPH - style.GAP.icon
  local words = {
    label.value(notice.title, { key = "title", fontWeight = "semibold", color = COLOR, maxWidth = room, maxLines = 2 }),
    label.quiet(notice.detail, { key = "detail", color = "on_surface", maxWidth = room, maxLines = MAX_LINES }),
  }

  if notice.line and notice.line ~= "" then
    table.insert(
      words,
      label.quiet(notice.line, { key = "line", fontSize = style.TYPE.mini, maxWidth = room, maxLines = 3 })
    )
  end

  table.insert(words, notice.button :: any)

  return ui.row({
    key = notice.key,
    width = width,
    padding = PADDING,
    gap = style.GAP.icon,
    radius = style.softened(RADIUS),
    fill = `{COLOR}/{FILL}`,
    border = `{COLOR}/{BORDER}`,
    align = "start",
  }, {
    ui.glyph({ key = "glyph", name = "alert-triangle", size = GLYPH, color = COLOR }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, words),
  })
end

-- What polkit can allow has a button. The rest was said, and goes away with a click.
local function buttonOf(view: views.View, problem: network.Problem): UiNode
  local op: any = if problem.cause == "denied" or problem.cause == "dismissed" then "allow" else "dismiss"

  return ui.button({
    key = "act",
    text = noctalia.tr(`problem.{problem.cause}.button`),
    variant = "outline",
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    enabled = view.network.busy == nil,
    onClick = function()
      view.handlers.send(op)
    end,
  })
end

-- The most urgent thing to say about the network, or nil. An exit node that is off takes the internet with it.
function M.of(view: views.View): UiNode?
  local current, width = view.network, view.width
  local problem, exit = current.problem, network.exit(current)

  if problem then
    return M.draw({
      key = "problem",
      title = noctalia.tr(`problem.{problem.cause}.title`),
      detail = noctalia.tr(`problem.{problem.cause}.advice`),
      line = if problem.cause == "unknown" or problem.cause == "send" then problem.line else nil,
      button = buttonOf(view, problem),
    }, width)
  elseif current.state ~= "running" then
    return nil
  elseif exit and not exit.isOnline then
    return M.draw({
      key = "exit",
      title = noctalia.tr("problem.exit.title", { name = exit.name }),
      detail = noctalia.tr("problem.exit.advice"),
    }, width)
  elseif #current.health > 0 then
    return M.draw({
      key = "health",
      title = noctalia.tr("problem.health"),
      detail = table.concat(current.health, "\n"),
    }, width)
  end

  return nil
end

return table.freeze(M)
