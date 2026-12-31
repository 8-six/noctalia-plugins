--!strict
-- Tables and lists: columns, rows that answer to the pointer, and the list that scrolls when they are too many. The
-- text of a row starts where the rest of the page does, so what lights a row goes a little past it on both sides.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("./style.luau")
local tokens = require("../shared/tokens.luau")

-- A width of 0 takes what the others leave.
export type Column = { width: number, name: string?, isEnd: boolean?, isMono: boolean?, isQuiet: boolean? }
export type Cell = { words: string, color: string? }
export type Item = { node: UiNode, height: number }

local HEIGHT, PAST = 26, 6
local LEAST = 0.3 -- of the width, for the column that takes the rest

local M = {}

-- The columns in pixels, for rows of this width.
function M.fit(columns: { Column }, width: number): { Column }
  local fitted: { Column } = {}
  local rest, taken = width - tokens.SCROLL_GUTTER - (#columns - 1) * style.SPACE.sm, 0

  for i, column in columns do
    fitted[i] = table.clone(column)
    fitted[i].width = style.text(column.width)
    rest -= fitted[i].width
    taken += fitted[i].width
  end

  -- With a large text, the others give way to the one that takes the rest.
  local least = (rest + taken) * LEAST
  local share = if rest < least then (rest + taken - least) / taken else 1

  for _, column in fitted do
    column.width = if column.width == 0 then math.max(rest, least) else column.width * share
  end

  return fitted
end

local function cells(columns: { Column }, values: { Cell }): { UiNode }
  local children: { UiNode } = {}

  for i, column in columns do
    local value = values[i]
    local words = label.value(value.words, {
      fontFamily = if column.isMono then style.FONT else nil,
      fontSize = style.TYPE.dense,
      color = value.color or (if column.isQuiet then "on_surface_variant" else nil),
    })
    children[i] = label.cell(column.width, if column.isEnd then "end" else "start", words)
  end

  return children
end

-- A row of any content. `onClick` makes the whole of it a target.
function M.item(id: string, height: number, children: { UiNode }, isChosen: boolean, onClick: (() -> ())?): Item
  local props: UiFlexProps = {
    key = id,
    height = height,
    paddingH = PAST,
    gap = style.SPACE.sm,
    radius = style.softened(style.RADIUS.md),
    fill = if isChosen then style.TRACK else nil,
    align = "center",
    onClick = onClick,
  }
  local node = ui.row(props, children)

  return { node = if onClick then lit.on(id, node) else node, height = height }
end

function M.row(id: string, columns: { Column }, values: { Cell }, isChosen: boolean, onClick: (() -> ())?): Item
  return M.item(id, style.text(HEIGHT), cells(columns, values), isChosen, onClick)
end

-- A line of the list that is only said.
function M.words(id: string, words: string, width: number, color: string?): Item
  return M.item(
    id,
    style.text(HEIGHT),
    { label.quiet(words, { key = "words", color = color, maxWidth = width }) },
    false
  )
end

-- What this many rows take.
function M.lines(count: number): number
  return count * style.text(HEIGHT)
end

-- The names of the columns, over a line.
function M.heading(columns: { Column }): UiNode
  local plain: { Column }, names: { Cell } = {}, {}

  for i, column in columns do
    plain[i] = { width = column.width, isEnd = column.isEnd }
    names[i] = { words = column.name or "", color = "on_surface_variant" }
  end

  return ui.column({ key = "heading", align = "stretch" }, {
    ui.row({ key = "names", height = style.text(HEIGHT), gap = style.SPACE.sm, align = "center" }, cells(plain, names)),
    ui.separator({ key = "line" }),
  })
end

function M.headingHeight(): number
  return style.text(HEIGHT) + 1
end

function M.heightOf(items: { Item }): number
  local total = 0

  for _, item in items do
    total += item.height
  end

  return total
end

-- As high as its rows, up to `most`: from there on it scrolls.
function M.list(key: string, width: number, most: number, items: { Item }, sticks: boolean?): UiNode
  local inset = tokens.SCROLL_INSET
  local wanted = M.heightOf(items)
  local height = math.max(style.text(HEIGHT), math.min(wanted, most))
  -- What scrolls may not show over the heading.
  local above = if wanted > most then 0 else inset.y
  local children: { UiNode } = {}

  for i, item in items do
    children[i] = item.node
  end

  -- The scroll keeps a margin around what it shows, which lies outside of the room that the list takes.
  return ui.column({ key = key, width = width, height = height, align = "start" }, {
    ui.column({
      key = "outside",
      width = width + 2 * (inset.x + PAST),
      height = height + inset.y + above,
      align = "stretch",
      translateX = -inset.x - PAST,
      translateY = -above,
    }, { ui.scroll({ key = "scroll", flexGrow = 1, align = "stretch", stickToBottom = sticks == true }, children) }),
  })
end

return table.freeze(M)
