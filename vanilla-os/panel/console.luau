--!strict
-- The lines of a log, the last in sight until the user scrolls away from it.

local label = require("../shared/label.luau")
local progress = require("../lib/progress.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")

local FONT, SIZE = "monospace", 10.5
local LINE = 17
local PADDING = 8
local WRAPPED = 4 -- lines that one may take

local M = {}

function M.height(rows: number): number
  return style.text(LINE) * rows + 2 * PADDING
end

-- One line of a log without a box around it. A calm one has no color for an error.
function M.line(key: string, line: progress.Line, width: number, maxLines: number, isCalm: boolean?): UiNode
  local words = string.gsub(line.text, " %-+ ABSystemRunOperation$", "")

  return label.quiet(if line.time then `{line.time} {words}` else words, {
    key = key,
    fontFamily = FONT,
    fontSize = SIZE,
    color = if progress.isError(line.text) and not isCalm then "error" else nil,
    maxWidth = width,
    maxLines = maxLines,
  })
end

function M.draw(key: string, lines: { progress.Line }, width: number, rows: number): UiNode
  local room = width - 2 * PADDING - tokens.SCROLL_GUTTER
  local children: { UiNode } = {}

  for i, line in lines do
    children[i] = M.line(`line{i}`, line, room, WRAPPED)
  end

  if #children == 0 then
    children[1] = label.quiet(noctalia.tr("log.empty"), { key = "empty", maxWidth = room })
  end

  return ui.column({
    key = key,
    width = width,
    height = M.height(rows),
    paddingH = PADDING - tokens.SCROLL_INSET.x,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "stretch",
    clip = true,
  }, {
    ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, stickToBottom = true }, children),
  })
end

return table.freeze(M)
