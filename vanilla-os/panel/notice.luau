--!strict
-- What went wrong and what to do about it, in a box of its own color. The command's own words come last and small.

local console = require("./console.luau")
local label = require("../shared/label.luau")
local problem = require("../lib/problem.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Notice = { key: string, title: string, detail: string, line: string? }

local GLYPH, PADDING = 16, 10
local MAX_LINES, MAX_WORDS = 6, 3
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
    table.insert(words, console.line("line", { time = nil, text = notice.line }, room, MAX_WORDS, true))
  end

  return ui.row({
    key = notice.key,
    width = width,
    padding = PADDING,
    gap = style.GAP.icon,
    radius = style.softened(style.RADIUS.md),
    fill = `{COLOR}/{FILL}`,
    border = `{COLOR}/{BORDER}`,
    align = "start",
  }, {
    ui.glyph({ key = "glyph", name = "alert-triangle", size = GLYPH, color = COLOR }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, words),
  })
end

-- `hasLine` is false where the log is in sight and has it.
function M.problem(found: problem.Problem, width: number, root: string, hasLine: boolean): UiNode
  return M.draw({
    key = "problem",
    title = text.cause(found),
    detail = text.advice(found, root),
    line = if hasLine then found.line else nil,
  }, width)
end

return table.freeze(M)
