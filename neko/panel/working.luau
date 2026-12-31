--!strict
-- The panel while the service works: what it does, for how long, and what the programs print.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local MARK, GLYPH = 44, 24
local LINE, PADDING, ROWS = 17, 8, 9
local FONT, SIZE = "monospace", 10.5

local M = {}

-- The last lines of a command, with the newest in sight.
function M.console(lines: { string }, width: number, rows: number): UiNode
  local children: { UiNode } = {}

  for i, line in lines do
    children[i] = label.quiet(line, {
      key = `line{i}`,
      fontFamily = FONT,
      fontSize = SIZE,
      maxWidth = width - 2 * PADDING - tokens.SCROLL_GUTTER,
      maxLines = 4,
    })
  end

  return ui.column({
    key = "console",
    width = width,
    height = style.text(LINE) * rows + 2 * PADDING,
    paddingH = PADDING - tokens.SCROLL_INSET.x,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "stretch",
    clip = true,
  }, {
    ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, stickToBottom = true }, children),
  })
end

function M.draw(view: views.View): { UiNode }
  local current = view.room
  local width = style.inside(view.width)
  local clock = text.clock(noctalia.nowMs() - current.workedAt)
  local words = width - MARK - style.SPACE.md
  local title = if current.workImage
    then noctalia.tr(`work.{current.work}_image`, { browser = text.image(current.workImage) })
    else text.state(current)
  local step = current.step or "checking"

  local children: { UiNode } = {
    ui.row({ key = "now", gap = style.SPACE.md, align = "center" }, {
      ui.column({
        key = "mark",
        width = MARK,
        height = MARK,
        radius = style.round(MARK),
        fill = "primary/0.14",
        align = "center",
        justify = "center",
      }, { ui.glyph({ name = "loader-2", size = GLYPH, color = "primary", rotation = view.angle }) }),
      ui.column({ key = "words", width = words, gap = style.GAP.mark, align = "start" }, {
        label.value(title, {
          key = "title",
          fontSize = style.TYPE.title,
          fontWeight = "bold",
          maxWidth = words,
        }),
        label.quiet(`{clock} · {noctalia.tr(`step.{step}`)}`, { key = "step", maxWidth = words, maxLines = 2 }),
      }),
    }),
  }

  if #current.lines > 0 then
    table.insert(children, M.console(current.lines, width, ROWS))
  end

  if current.step == "pulling" then
    table.insert(
      children,
      ui.button({
        key = "cancel",
        text = noctalia.tr("cancel"),
        variant = "outline",
        controlSize = "sm",
        contentAlign = "center",
        fontSize = style.TYPE.dense,
        onClick = function()
          view.handlers.send("cancel")
        end,
      })
    )
  end

  return { style.card("working", children) }
end

return table.freeze(M)
