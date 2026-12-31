--!strict
-- The rows of processes or apps under their headings, in the three designs.

local appicon = require("./appicon.luau")
local columns = require("../lib/columns.luau")
local format = require("../lib/format.luau")
local gestures = require("./gesture.luau")
local headings = require("./heading.luau")
local label = require("../shared/label.luau")
local menu = require("./menu.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")
local stack = require("../shared/stack.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

type Row = rows.Row
type Column = headings.Column
type Design = { row: number, icon: number, hasTint: boolean, isTree: boolean }
-- What the rows have in common.
type Look = {
  design: Design,
  shape: headings.Table,
  icons: { [string]: string? },
  width: number, -- of a row
  height: number,
  most: { [string]: number }, -- of the rows, for the tint
}
type Memo = { signature: string, node: UiNode }

local SPACE = style.SPACE
local GAP = style.GAP.mark -- between two cells
local DESIGNS: { [string]: Design } = {
  heat = { row = 30, icon = 18, hasTint = true, isTree = false },
  plain = { row = 36, icon = 22, hasTint = false, isTree = false },
  tree = { row = 30, icon = 18, hasTint = true, isTree = true },
}
local WIDTHS: { [string]: number } = { pid = 72, user = 88, threads = 84, memory = 96, cpu = 108 }
local NAME_LEAST = 150
local NAME_RESERVE = 70 -- for the icon and the count beside a name
local EMPTY_HEIGHT = 120
local TWIST, TWIST_GLYPH = 28, 14
local CORNER = 3
local FAINTEST, STRONGEST = 0.03, 0.36 -- of the tint
local LEAST_CPU = 0.02 -- the tint compares the rows, and an idle computer keeps them faint
local SCROLL_MARGIN = tokens.SCROLL_INSET.x
local HOVER = 0.12 -- what is seen of the button over a row, which is all that its hover and its focus show

local memos: { [any]: Memo } = setmetatable({}, { __mode = "k" }) :: any -- by selection

local M = {}

local function widthOf(id: columns.Id): number
  return style.text(WIDTHS[id]) + GAP
end

local function shapeOf(self: selections.Selection, width: number): headings.Table
  local rowWidth = width - 2 * SCROLL_MARGIN - tokens.SCROLL_GUTTER
  local ids = columns.shown(selections.columnsOf(self))

  -- Only a process has one, and in the tree they are below the apps.
  if selections.isByApp(self) and self.list ~= "tree" then
    local index = table.find(ids, "pid" :: columns.Id)

    if index then
      table.remove(ids, index)
    end
  end

  if self.drag then
    ids = self.drag.order
  end

  ids = columns.fitting(ids, widthOf, rowWidth - style.text(NAME_LEAST))
  local nameWidth = rowWidth

  for _, id in ids do
    nameWidth -= widthOf(id)
  end

  local x = SCROLL_MARGIN + nameWidth
  local list: { Column } = {}

  for i, id in ids do
    list[i] = { id = id, x = x + GAP, width = widthOf(id) - GAP }
    x += widthOf(id)
  end

  return {
    name = { id = "name", x = SCROLL_MARGIN, width = nameWidth },
    columns = list,
    width = width,
    widthOf = widthOf,
  }
end

local function nameCell(self: selections.Selection, row: Row, look: Look): UiNode
  local width, icon = look.shape.name.width, look.design.icon
  local children: { UiNode } = {}

  if look.design.isTree then
    local isOpen = self.open[row.id] and not row.isChild
    local canExpand = #row.processes > 1
    table.insert(
      children,
      ui.row(
        { key = "twist", width = TWIST, justify = "center" },
        if canExpand
          then {
            ui.glyph({
              name = if isOpen then "chevron-down" else "chevron-right",
              size = TWIST_GLYPH,
              color = "on_surface_variant",
            }),
          }
          else {}
      )
    )
  end

  if row.isChild then
    table.insert(children, ui.row({ key = "indent", width = icon, height = icon }, {}))
  else
    table.insert(children, appicon.draw(look.icons[row.app], icon))
  end

  local weight: "medium" | "normal" = if row.isChild then "normal" else "medium"
  local most = width - NAME_RESERVE - (if look.design.isTree then TWIST else 0)
  table.insert(children, label.value(row.name, { key = "name", fontWeight = weight, maxWidth = most }))

  if #row.processes > 1 then
    table.insert(children, label.quiet(tostring(#row.processes), { key = "count" }))
  end

  return ui.row({
    key = "name",
    width = width,
    height = look.height,
    paddingH = SPACE.sm,
    gap = SPACE.sm,
    align = "center",
  }, children)
end

local function valueOf(row: Row, id: rows.Column): string
  if id == "cpu" then
    return format.percent(row.cpu, 1)
  elseif id == "memory" then
    return format.bytes(row.memory)
  elseif id == "threads" then
    return tostring(row.threads)
  elseif id == "pid" then
    return tostring(row.pid or "")
  end

  return row.user
end

local function tintOf(row: Row, id: rows.Column, look: Look): UiColor?
  if not look.design.hasTint or (id ~= "cpu" and id ~= "memory") then
    return nil
  end

  local share = (if id == "cpu" then row.cpu else row.memory) / look.most[id]
  local color = style.color(if id == "cpu" then "processor" else "memory")

  return string.format("%s/%.3f", color, FAINTEST + (STRONGEST - FAINTEST) * share)
end

local function cell(row: Row, column: Column, look: Look): UiNode
  local isMain = column.id == "cpu" or column.id == "memory"
  local value = valueOf(row, column.id)
  local options: UiLabelProps = { maxWidth = column.width - 2 * SPACE.sm }

  return ui.row({
    key = column.id,
    width = column.width,
    height = look.height - GAP,
    paddingH = SPACE.sm,
    align = "center",
    justify = "end",
    radius = style.softened(CORNER),
    fill = tintOf(row, column.id, look),
  }, { if isMain then label.value(value, options) else label.quiet(value, options) })
end

-- Only a button hears the right click, and it has no children. So it lies over the row, almost invisible.
local function cover(self: selections.Selection, row: Row, look: Look): UiNode
  return ui.button({
    key = "cover",
    width = look.width,
    height = look.height,
    variant = "ghost",
    controlSize = "sm",
    opacity = HOVER,
    tooltip = row.command,
    onClick = function()
      gestures.click(self, row)
    end,
    onRightClick = function()
      menu.row(self, row)
    end,
  })
end

local function line(self: selections.Selection, row: Row, look: Look): UiNode
  local cells: { UiNode } = { nameCell(self, row, look) }

  for i, column in look.shape.columns do
    cells[i + 1] = cell(row, column, look)
  end

  local fill: UiColor? = nil

  if selections.isConfirming(self, row) then
    fill = "error/0.25"
  elseif self.picked == row.id then
    fill = "primary/0.2"
  end

  local layers = {
    ui.row({
      key = "cells",
      width = look.width,
      height = look.height,
      gap = GAP,
      align = "center",
      radius = style.radius(style.RADIUS.md),
      fill = fill,
    }, cells),
    cover(self, row, look),
  }

  if look.design.isTree and #row.processes > 1 then
    local twist = ui.button({
      key = "twist",
      width = TWIST,
      height = look.height,
      variant = "ghost",
      controlSize = "sm",
      opacity = HOVER,
      onClick = function()
        selections.expand(self, row.id, not self.open[row.id])
      end,
    })
    table.insert(layers, stack.at(SPACE.sm, 0, twist))
  end

  return stack.new(look.width, look.height, layers, row.id)
end

local function section(key: string, look: Look): UiNode
  return ui.row({
    key = `section:{key}`,
    width = look.width,
    height = look.height,
    paddingH = SPACE.md,
    align = "center",
  }, { label.value(noctalia.tr(key), { fontWeight = "bold" }) })
end

-- A computer always has processes, so without a filter the list is on its way.
local function empty(self: selections.Selection): UiNode
  local isFiltered = self.query ~= ""
  local children = { label.quiet(noctalia.tr(if isFiltered then "none" else "list.reading")) }

  if isFiltered then
    children[2] = ui.button({
      key = "clear",
      text = noctalia.tr("list.clear"),
      variant = "outline",
      controlSize = "sm",
      onClick = function()
        self.query = ""
        selections.focusFilter(self)
      end,
    })
  end

  return ui.column(
    { key = "none", gap = SPACE.sm, height = style.text(EMPTY_HEIGHT), align = "center", justify = "center" },
    children
  )
end

local function lines(self: selections.Selection, look: Look): { UiNode }
  if #self.shown == 0 then
    return { empty(self) }
  end

  local nodes: { UiNode } = {}
  local isBackground: boolean? = nil

  for _, row in self.shown do
    if look.design.isTree and row.isBackground ~= isBackground then
      isBackground = row.isBackground
      table.insert(nodes, section(if isBackground then "list.background" else "apps", look))
    end

    table.insert(nodes, line(self, row, look))
  end

  local hidden = #self.all - #self.shown

  if hidden > 0 then
    local more = label.quiet(noctalia.trp("list.more", hidden))
    table.insert(
      nodes,
      ui.row(
        { key = "more", width = look.width, height = look.height, paddingH = SPACE.md, align = "center" },
        { more }
      )
    )
  end

  return nodes
end

local function lookOf(self: selections.Selection, view: views.View, shape: headings.Table): Look
  local design = DESIGNS[self.list]
  local look: Look = {
    design = design,
    shape = shape,
    icons = view.icons,
    width = shape.width - 2 * SCROLL_MARGIN - tokens.SCROLL_GUTTER,
    height = style.text(design.row),
    most = { cpu = LEAST_CPU, memory = 1 },
  }

  for _, row in self.shown do
    look.most.cpu = math.max(look.most.cpu, row.cpu)
    look.most.memory = math.max(look.most.memory, row.memory)
  end

  return look
end

-- The rows stay as they are until something in them changes, so that a drag of a heading stays cheap.
local function body(
  self: selections.Selection,
  view: views.View,
  shape: headings.Table,
  height: number,
  isChanged: boolean
): UiNode
  local signature = `{self.revision}:{shape.width}:{height}:{self.list}:{style.color("processor")}`
  local memo = memos[self]

  if memo and memo.signature == signature and not isChanged then
    return memo.node
  end

  local node =
    ui.scroll({ key = "rows", height = height, revealKey = self.revealed }, lines(self, lookOf(self, view, shape)))
  memos[self] = { signature = signature, node = node }

  return node
end

-- `isChanged` is what selections.refresh said.
function M.draw(self: selections.Selection, view: views.View, width: number, height: number, isChanged: boolean): UiNode
  local shape, headHeight = shapeOf(self, width), headings.height()

  local layers = {
    ui.column({ key = "body", width = width, height = height }, {
      ui.row({ key = "head", width = width, height = headHeight }, {}),
      ui.box({ key = "line", width = width, height = 1, fill = "outline_variant" }),
      body(self, view, shape, height - headHeight - 1, isChanged),
    }),
  }

  for _, layer in headings.layers(self, shape, height) do
    table.insert(layers, layer)
  end

  local node = stack.new(width, height, layers, "list")
  node.props.clip = true

  return node
end

return table.freeze(M)
