--!strict
-- What stands above a time chart: the headline of a single series, or one entry per series.

local chart = require("./chart.luau")
local columnchart = require("./columnchart.luau")
local palette = require("./palette.luau")
local readouts = require("./readouts.luau")
local style = require("./style.luau")
local text = require("./text.luau")
local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")

type Model = types.Model

export type Props = {
  model: Model,
  width: number,
  maxRows: number,
  focus: number?,
  onFocus: ((index: number?) -> ())?,
}

type Entry = { name: string, color: string, value: number?, unit: string?, first: number? }

local ENTRY_WIDTH, ENTRY_HEIGHT = 150, 24
local HEADLINE_HEIGHT = 44
local GAP = style.SPACE.xs

local M = {}

local cache: { [Model]: { Entry } } = setmetatable({}, { __mode = "k" }) :: any

-- A sum of percentages means nothing: those show the last column.
local function columnValue(model: Model, group: types.ColumnGroup): number?
  local unit = group.unit or model.unit or ""
  return if string.find(unit, "^percent") then group.values[#group.values] else group.total
end

local function buildEntries(model: Model): { Entry }
  local entries: { Entry } = {}

  for i, series in model.series or {} do
    table.insert(entries, {
      name = text.seriesName(series.name, i),
      color = chart.color(model, i),
      value = series.last,
      unit = series.unit or model.unit,
      first = series.first,
    })
  end

  for i, group in if model.columns then model.columns.groups else {} do
    table.insert(entries, {
      name = text.seriesName(group.name, i),
      color = columnchart.color(model, i),
      value = columnValue(model, group),
      unit = group.unit or model.unit,
    })
  end

  return entries
end

local function entriesOf(model: Model): { Entry }
  local entries = cache[model] or buildEntries(model)
  cache[model] = entries

  return entries
end

local function columnsFor(props: Props): number
  return math.max(1, (props.width + GAP) // (ENTRY_WIDTH + GAP))
end

function M.height(props: Props): number
  local count = #entriesOf(props.model)

  if count <= 1 then
    return HEADLINE_HEIGHT
  end

  local rows = math.min(props.maxRows, math.ceil(count / columnsFor(props)))

  return rows * ENTRY_HEIGHT + (rows - 1) * GAP
end

local function headline(model: Model, source: Entry, tween: readouts.Tween): UiNode
  local isTotal = model.columns ~= nil and not string.find(source.unit or "", "^percent")
  local step = if isTotal then nil else thresholds.active(model.thresholds, source.value)
  local color = palette.threshold(if step then step.color else nil, model.colors, "on_surface")
  local children = {
    readouts.number(source.value, source.unit, model.decimals, color, style.TYPE.hero, tween, "last"),
  }
  local delta = readouts.delta(source.first, source.value)

  if delta then
    table.insert(children, ui.column({ paddingV = 7 }, { delta }))
  elseif isTotal then
    local total =
      ui.label({ text = noctalia.tr("card.total"), fontSize = style.TYPE.label, color = "on_surface_variant" })
    table.insert(children, ui.column({ paddingV = 7 }, { total }))
  end

  return ui.row({ key = "headline", height = HEADLINE_HEIGHT, gap = style.SPACE.md, align = "end" }, children)
end

local function chip(props: Props, source: Entry, index: number, width: number): UiNode
  local isFocused = props.focus == index
  local onFocus = props.onFocus

  return ui.row({
    key = `entry{index}`,
    width = width,
    height = ENTRY_HEIGHT,
    gap = 6,
    align = "center",
    paddingH = 8,
    radius = style.FULL,
    fill = if isFocused then "primary/0.16" else "on_surface/0.05",
    opacity = if props.focus == nil or isFocused then 1 else 0.6,
    onClick = if onFocus
      then function()
        onFocus(if isFocused then nil else index)
      end
      else nil,
  }, {
    ui.box({ width = 8, height = 8, radius = 4, fill = source.color }),
    ui.label({
      text = source.name,
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
      flexGrow = 1,
      maxLines = 1,
    }),
    ui.label({
      text = text.value(source.value, source.unit, props.model.decimals),
      fontSize = style.TYPE.caption,
      fontWeight = "semibold",
      color = "on_surface",
    }),
  })
end

local function rest(count: number, width: number): UiNode
  return ui.row({ key = "rest", width = width, height = ENTRY_HEIGHT, align = "center", paddingH = 8 }, {
    ui.label({
      text = noctalia.tr("card.more", { count = count }),
      fontSize = style.TYPE.caption,
      color = "on_surface_variant",
    }),
  })
end

function M.draw(props: Props, tween: readouts.Tween): UiNode
  local entries = entriesOf(props.model)

  if #entries == 1 then
    return headline(props.model, entries[1], tween)
  end

  local columns = columnsFor(props)
  local width = (props.width - (columns - 1) * GAP) / columns
  local total = #entries + (props.model.hiddenSeries or 0)
  local cells = columns * props.maxRows
  local shown = if total > cells then cells - 1 else #entries
  local rows: { UiNode } = {}

  for first = 1, math.min(total, cells), columns do
    local chips: { UiNode } = {}

    for index = first, math.min(first + columns - 1, shown) do
      table.insert(chips, chip(props, entries[index], index, width))
    end

    if total > shown and first + columns > shown then
      table.insert(chips, rest(total - shown, width))
    end

    table.insert(rows, ui.row({ key = `entries{first}`, gap = GAP }, chips))
  end

  return ui.column({ key = "legend", gap = GAP }, rows)
end

return table.freeze(M)
