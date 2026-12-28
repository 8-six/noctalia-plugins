--!strict
-- What goes with a chart: the headline of a single series, or one entry per series. A click on an
-- entry shows that series alone, and pointing at it fades the others.

local chart = require("./chart.luau")
local columnchart = require("./columnchart.luau")
local interaction = require("../lib/interaction.luau")
local looks = require("../lib/look.luau")
local palette = require("./palette.luau")
local plot = require("./plot.luau")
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
  look: looks.Look,
  state: interaction.State,
  events: interaction.Events?,
}

type Entry = {
  name: string,
  color: string,
  value: number?, -- the newest, or the total of a column chart
  min: number?,
  max: number?,
  unit: string?,
  first: number?,
}

-- How the entries share the width. On a single line each has a width of its own.
type Grid = { columns: number, rows: number, width: number, hasValues: boolean, widths: { number }? }

local HINT_RADIUS = 4
local ENTRY_WIDTH, NARROW_ENTRY_WIDTH, ENTRY_HEIGHT = 148, 84, 18
local HEADLINE_HEIGHT = 28
local SWATCH, SWATCH_RADIUS = 8, 2.5
local NAME_GAP = 6
local VALUE_ROOM = 64
local GAP, LINE_GAP = style.SPACE.sm, style.SPACE.lg
local MAX_ENTRY_WIDTH = 220
local REST_WIDTH = 48 -- of "+N"
local LEAST_NAMES = 3 -- with fewer than this, names matter more than values
local MAX_NAMES = 12 -- in the tooltip of "+N"

local M = {}

local cache: { [Model]: { Entry } } = setmetatable({}, { __mode = "k" }) :: any

local function gridOf(props: Props, count: number, entryWidth: number, hasValues: boolean): Grid
  local room = props.width
  local columns = math.max(1, (room + GAP) // (entryWidth + GAP))

  if columns * math.max(1, props.maxRows) < count then
    room -= style.text(REST_WIDTH) + GAP
    columns = math.max(1, (room + GAP) // (entryWidth + GAP))
  end

  local lines = math.ceil(count / columns)

  -- As many rows with fewer columns fills the last one better: 2 and 2, not 3 and 1.
  while lines > 1 and lines <= props.maxRows and math.ceil(count / (columns - 1)) == lines do
    columns -= 1
  end

  -- A few entries share the whole width, but a name stays close to its value.
  local shared = (room - (math.min(columns, count) - 1) * GAP) / math.min(columns, count)

  return {
    columns = columns,
    rows = math.min(math.max(1, props.maxRows), math.ceil(count / columns)),
    width = math.max((room - (columns - 1) * GAP) / columns, math.min(shared, style.text(MAX_ENTRY_WIDTH))),
    hasValues = hasValues,
  }
end

local function countOf(model: Model): number
  return #(model.series or {}) + (if model.columns then #model.columns.groups else 0) + (model.hiddenSeries or 0)
end

function M.isHeadline(model: Model): boolean
  return countOf(model) <= 1
end

-- A sum of percentages means nothing: those show the last column.
local function columnValue(model: Model, group: types.ColumnGroup): number?
  local unit = group.unit or model.unit or ""
  return if string.find(unit, "^percent") then group.values[#group.values] else group.total
end

-- The colors come later, because the theme can change while the data stays.
local function buildEntries(model: Model): { Entry }
  local entries: { Entry } = {}

  for i, series in model.series or {} do
    table.insert(entries, {
      name = text.seriesName(series.name, i),
      color = "",
      value = series.last,
      min = series.min,
      max = series.max,
      unit = series.unit or model.unit,
      first = series.first,
    })
  end

  for i, group in if model.columns then model.columns.groups else {} do
    table.insert(entries, {
      name = text.seriesName(group.name, i),
      color = "",
      value = columnValue(model, group),
      min = math.min(math.huge, table.unpack(group.values)),
      max = math.max(-math.huge, table.unpack(group.values)),
      unit = group.unit or model.unit,
    })
  end

  return entries
end

local function entriesOf(props: Props): { Entry }
  local model = props.model
  local entries = cache[model] or buildEntries(model)
  local colorOf = if model.columns then columnchart.color else chart.color
  cache[model] = entries

  for i, entry in entries do
    entry.color = colorOf(model, i, props.look)
  end

  return entries
end

local function shownValue(entry: Entry, kind: string): number?
  if kind == "min" then
    return entry.min
  end

  return if kind == "max" then entry.max else entry.value
end

local function valueText(props: Props, entry: Entry): string
  return text.value(shownValue(entry, props.look.legendValue), entry.unit, props.model.decimals)
end

-- All the entries side by side, or nil when they do not fit.
local function lineOf(props: Props, entries: { Entry }, hasValues: boolean): Grid?
  local widths: { number } = {}
  local taken = (#entries - 1) * LINE_GAP

  for i, entry in entries do
    local width = SWATCH + NAME_GAP + plot.textWidth(entry.name, style.TYPE.dense)

    if hasValues then
      width += NAME_GAP + plot.textWidth(valueText(props, entry), style.TYPE.dense)
    end

    widths[i] = width
    taken += width
  end

  return if taken <= props.width
    then { columns = #entries, rows = 1, width = 0, hasValues = hasValues, widths = widths }
    else nil
end

-- One line if the entries fit, then a few lines in columns. Values are dropped when that lets more series show.
local function bestGrid(props: Props, count: number): Grid
  local hasValues = props.look.legendValue ~= "none"
  local entries = entriesOf(props)
  local isWhole = #entries == count
  local line = if isWhole then lineOf(props, entries, hasValues) else nil

  if line then
    return line
  end

  local wide =
    gridOf(props, count, if hasValues then style.text(ENTRY_WIDTH) else style.text(NARROW_ENTRY_WIDTH), hasValues)

  if not hasValues or wide.columns * wide.rows >= count then
    return wide
  end

  local short = if isWhole then lineOf(props, entries, false) else nil
  local narrow = short or gridOf(props, count, style.text(NARROW_ENTRY_WIDTH), false)

  return if narrow.columns * narrow.rows >= count or wide.columns * wide.rows < LEAST_NAMES then narrow else wide
end

-- A chart of one series always keeps its number: it is what the card is about.
function M.height(props: Props): number
  local count = countOf(props.model)

  if count <= 1 then
    return style.text(HEADLINE_HEIGHT)
  end

  if props.look.legend == "hidden" then
    return 0
  end

  local rows = bestGrid(props, count).rows

  return rows * style.text(ENTRY_HEIGHT) + (rows - 1) * GAP
end

local function headline(props: Props, source: Entry, tween: readouts.Tween): UiNode
  local model = props.model
  local isTotal = model.columns ~= nil and not string.find(source.unit or "", "^percent")
  local step = if isTotal then nil else thresholds.active(model.thresholds, source.value)
  local color = palette.threshold(if step then step.color else nil, model.colors, "on_surface")
  local children = {
    readouts.number(source.value, source.unit, model.decimals, color, style.TYPE.header, tween, "last"),
  }
  local delta = if props.look.hasDelta then readouts.delta(source.first, source.value) else nil

  if delta then
    table.insert(children, delta)
  elseif isTotal then
    local total =
      ui.label({ text = noctalia.tr("card.total"), fontSize = style.TYPE.dense, color = "on_surface_variant" })
    table.insert(children, total)
  end

  return ui.row(
    { key = "headline", height = style.text(HEADLINE_HEIGHT), gap = style.SPACE.md, align = "center" },
    children
  )
end

local function chip(props: Props, source: Entry, index: number, grid: Grid): UiNode
  local own = if grid.widths then grid.widths[index] else nil
  local state, events = props.state, props.events
  local isFocused = state.focus == index
  local children = {
    ui.box({ width = SWATCH, height = SWATCH, radius = style.softened(SWATCH_RADIUS), fill = source.color }),
    ui.label({
      text = source.name,
      fontSize = style.TYPE.dense,
      color = if isFocused or state.hint == index then "on_surface" else "on_surface_variant",
      maxWidth = if own
        then nil
        else grid.width - SWATCH - 2 * NAME_GAP - (if grid.hasValues then style.text(VALUE_ROOM) else 0),
      maxLines = 1,
    }),
  }

  if grid.hasValues then
    table.insert(
      children,
      ui.label({
        text = valueText(props, source),
        fontSize = style.TYPE.dense,
        fontWeight = "medium",
      })
    )
  end

  return ui.row({
    key = `entry{index}`,
    width = own or grid.width,
    height = style.text(ENTRY_HEIGHT),
    gap = NAME_GAP,
    align = "center",
    opacity = if state.focus == nil or isFocused then 1 else 0.5,
    radius = style.softened(HINT_RADIUS),
    fill = if events and state.hint == index then "on_surface/0.08" else nil,
    onClick = if events
      then function()
        events.onFocus(index)
      end
      else nil,
    onHover = if events
      then function(isIn)
        if isIn == "true" then
          events.onHint(index)
        elseif state.hint == index then
          events.onHint(nil)
        end
      end
      else nil,
  }, children)
end

-- How many series did not fit, with their names under the pointer.
local function rest(entries: { Entry }, shown: number, total: number): UiNode
  local names: { string } = {}

  for i = shown + 1, math.min(#entries, shown + MAX_NAMES) do
    table.insert(names, entries[i].name)
  end

  if total > shown + #names then
    table.insert(names, "…")
  end

  return ui.row({
    key = "rest",
    height = style.text(ENTRY_HEIGHT),
    align = "center",
    tooltip = table.concat(names, "\n"),
  }, {
    ui.label({
      text = noctalia.tr("card.more", { count = total - shown }),
      fontSize = style.TYPE.mini,
      color = "on_surface_variant",
    }),
  })
end

function M.draw(props: Props, tween: readouts.Tween): UiNode
  local entries = entriesOf(props)

  if M.isHeadline(props.model) and entries[1] then
    return headline(props, entries[1], tween)
  end

  local total = countOf(props.model)
  local grid = bestGrid(props, total)
  local cells = grid.columns * grid.rows
  local shown = math.min(#entries, total, cells)
  local last = math.min(shown + 1, cells) -- where "+N" goes
  local rows: { UiNode } = {}

  for first = 1, math.min(total, cells), grid.columns do
    local chips: { UiNode } = {}

    for index = first, math.min(first + grid.columns - 1, shown) do
      table.insert(chips, chip(props, entries[index], index, grid))
    end

    -- "+N" goes right after the last series.
    if total > shown and last >= first and last < first + grid.columns then
      table.insert(chips, rest(entries, shown, total))
    end

    table.insert(rows, ui.row({ key = `entries{first}`, gap = if grid.widths then LINE_GAP else GAP }, chips))
  end

  return ui.column({ key = "legend", gap = GAP }, rows)
end

return table.freeze(M)
