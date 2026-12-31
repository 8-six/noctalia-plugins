--!strict
-- A list whose rows can be clicked, and which scrolls when it is long.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")

export type Row = {
  id: string,
  mark: UiNode,
  name: string,
  value: string,
  valueColor: string?,
  isStrong: boolean?,
  isFaint: boolean?, -- out of reach
  onClick: () -> (),
}

local HEIGHT, RADIUS = 32, 6
local PADDING = 6 -- the fill under the pointer reaches past the text
local FAINT = 0.6
local VALUE = 128 -- the most a value takes
local MARK = 16 -- the widest

local M = { HEIGHT = HEIGHT }

function M.dot(color: string, isHollow: boolean?): UiNode
  local size = 8

  return ui.box({
    key = "mark",
    width = size,
    height = size,
    radius = style.round(size),
    fill = if isHollow then `{color}/0` else color,
    border = color,
    borderWidth = if isHollow then 1 else 0,
  })
end

-- `width` is of the text: the row is wider by its padding, and starts further left.
function M.draw(row: Row, width: number): UiNode
  local value = if row.value == "" then 0 else style.text(VALUE)
  local room = width - MARK - 3 * style.GAP.block - value

  return lit.on(
    row.id,
    ui.row({
      key = row.id,
      width = width + 2 * PADDING,
      height = style.text(HEIGHT),
      paddingH = PADDING,
      gap = style.GAP.block,
      radius = style.softened(RADIUS),
      align = "center",
      opacity = if row.isFaint then FAINT else 1,
      translateX = -PADDING,
      onClick = row.onClick,
    }, {
      row.mark,
      label.value(row.name, {
        key = "name",
        maxWidth = room,
        fontWeight = if row.isStrong then "semibold" else nil,
      }),
      ui.spacer({ key = "room", flexGrow = 1 }),
      label.quiet(row.value, { key = "value", color = row.valueColor, maxWidth = style.text(VALUE) }),
    })
  )
end

-- What the children of a list have when it is so long that it scrolls.
function M.room(width: number, count: number, maxRows: number): number
  return if count > maxRows then width - tokens.SCROLL_GUTTER else width
end

function M.list(children: { UiNode }, width: number, count: number, maxRows: number): UiNode
  if count <= maxRows then
    return ui.column({ key = "rows", align = "start" }, children)
  end

  -- Half a row more shows that there is something below. The scroll keeps a margin of its own, so it starts further
  -- left and higher.
  local inset, insetTop = tokens.SCROLL_INSET.x + PADDING, tokens.SCROLL_INSET.y
  local height = style.text(HEIGHT) * (maxRows + 0.5)

  for _, child in children do
    child.props.translateX = 0
  end

  return ui.column({
    key = "view",
    width = width + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.column({ key = "frame", height = height + insetTop, align = "stretch", translateY = -insetTop }, {
      ui.scroll({ key = "scroll", flexGrow = 1, align = "start" }, children),
    }),
  })
end

return table.freeze(M)
