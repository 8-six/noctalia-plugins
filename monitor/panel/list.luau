--!strict
-- The list of processes or apps. A click on a heading orders it, and one on a row picks it.

local appicon = require("./appicon.luau")
local format = require("../lib/format.luau")
local meter = require("../ui/meter.luau")
local rows = require("../lib/rows.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../lib/tokens.luau")

type Row = rows.Row
type Column = { id: rows.Column, width: number, justify: "start" | "end" }
-- What the rows have in common.
type Look = { columns: { Column }, icons: { [string]: string? }, busiest: number }

local SPACE = style.SPACE
local HEAD_HEIGHT, ROW_HEIGHT, EMPTY_HEIGHT = 24, 28, 60
local PID, USER, THREADS, MEMORY = 56, 72, 60, 76
local BAR, BAR_HEIGHT, PERCENT = 104, 4, 44
local CPU_GAP = style.GAP.block
local ICON, CHEVRON = 18, 12
local NAME_RESERVE = 60 -- for the icon and the count beside a name
local BUSY = 0.1
local PID_LEAST, USER_LEAST = 460, 600 -- widths of a list with room for these columns
local SMALLEST_SCALE = 0.1 -- the bars compare the rows, and an idle computer keeps them short

local M = {}

local function columnOf(id: rows.Column, width: number, justify: "start" | "end"): Column
  return { id = id, width = width, justify = justify }
end

-- The name gets the room that the others leave.
local function columnsFor(width: number): { Column }
  local columns: { Column } = {}

  if width >= PID_LEAST then
    table.insert(columns, columnOf("pid", style.text(PID), "start"))
  end

  if width >= USER_LEAST and not style.isTextLarge() then
    table.insert(columns, columnOf("user", style.text(USER), "start"))
    table.insert(columns, columnOf("threads", style.text(THREADS), "end"))
  end

  table.insert(columns, columnOf("memory", style.text(MEMORY), "end"))
  table.insert(columns, columnOf("cpu", BAR + CPU_GAP + style.text(PERCENT) + SPACE.md, "end"))

  local room = width - 2 * SPACE.md - tokens.SCROLL_GUTTER

  for _, column in columns do
    room -= column.width + SPACE.md
  end

  table.insert(columns, 1, columnOf("name", room, "start"))

  return columns
end

local function heading(self: selections.Selection, column: Column): UiNode
  local isActive = self.column == column.id
  local children = {
    text.quiet(noctalia.tr(`column.{column.id}`), {
      key = "label",
      color = if isActive then "on_surface" else nil,
      fontWeight = if isActive then "semibold" else "normal",
    }),
  }

  if isActive then
    local name = if self.isDescending then "chevron-down" else "chevron-up"
    table.insert(children, ui.glyph({ key = "order", name = name, size = CHEVRON, color = "on_surface" }))
  end

  return ui.row({
    key = column.id,
    width = column.width,
    gap = style.GAP.mark,
    align = "center",
    justify = column.justify,
    onClick = function()
      selections.sortBy(self, column.id)
    end,
  }, children)
end

local function nameCell(row: Row, width: number, icon: string?): UiNode
  local children = {
    appicon.draw(icon, ICON),
    text.value(row.name, { key = "name", maxWidth = width - NAME_RESERVE }),
  }

  if #row.processes > 1 then
    table.insert(children, text.quiet(tostring(#row.processes), { key = "count", fontSize = style.TYPE.mini }))
  end

  return ui.row({ key = "name", width = width, gap = SPACE.sm, align = "center" }, children)
end

local function processorCell(row: Row, width: number, busiest: number): UiNode
  local percent = text.value(format.percent(row.cpu, 1), {
    fontWeight = if row.cpu > BUSY then "semibold" else "normal",
  })

  return ui.row({ key = "cpu", width = width, gap = CPU_GAP, align = "center", justify = "end" }, {
    meter.bar(row.cpu / busiest, style.color("processor"), BAR, BAR_HEIGHT),
    text.cell(style.text(PERCENT), "end", percent),
  })
end

local function cell(row: Row, column: Column, look: Look): UiNode
  if column.id == "name" then
    return nameCell(row, column.width, look.icons[row.app])
  elseif column.id == "cpu" then
    return processorCell(row, column.width, look.busiest)
  elseif column.id == "memory" then
    return text.cell(column.width, column.justify, text.value(format.bytes(row.memory)))
  elseif column.id == "pid" then
    return text.cell(column.width, column.justify, text.quiet(tostring(row.pid or "")))
  elseif column.id == "threads" then
    return text.cell(column.width, column.justify, text.quiet(tostring(row.threads)))
  end

  return text.cell(column.width, column.justify, text.quiet(row.user))
end

local function line(self: selections.Selection, row: Row, look: Look): UiNode
  local cells: { UiNode } = {}

  for i, column in look.columns do
    cells[i] = cell(row, column, look)
  end

  return ui.row({
    key = row.id,
    height = style.text(ROW_HEIGHT),
    gap = SPACE.md,
    paddingH = SPACE.sm,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    fill = if self.picked == row.id then "primary/0.2" else "surface/0",
    tooltip = row.command,
    onClick = function()
      selections.toggle(self, row.id)
    end,
  }, cells)
end

local function lines(self: selections.Selection, look: Look): { UiNode }
  if #self.shown == 0 then
    return {
      ui.row({ key = "none", height = style.text(EMPTY_HEIGHT), align = "center", justify = "center" }, {
        text.quiet(noctalia.tr("none")),
      }),
    }
  end

  local nodes: { UiNode } = {}

  for i, row in self.shown do
    nodes[i] = line(self, row, look)
  end

  return nodes
end

function M.draw(self: selections.Selection, icons: { [string]: string? }, width: number, height: number): UiNode
  local look: Look = { columns = columnsFor(width), icons = icons, busiest = SMALLEST_SCALE }
  local headings: { UiNode } = {}
  local headHeight = style.text(HEAD_HEIGHT)

  for i, column in look.columns do
    headings[i] = heading(self, column)
  end

  for _, row in self.shown do
    look.busiest = math.max(look.busiest, row.cpu)
  end

  return ui.column({ key = "list", width = width, height = height, clip = true }, {
    -- The rows start further in, by their own padding and the margin of the scroll.
    ui.row({ key = "head", height = headHeight, gap = SPACE.md, paddingH = SPACE.md, align = "center" }, headings),
    ui.box({ key = "line", width = width, height = 1, fill = "outline_variant" }),
    ui.scroll({ key = "rows", height = height - headHeight - 1, revealKey = self.revealed }, lines(self, look)),
  })
end

return table.freeze(M)
