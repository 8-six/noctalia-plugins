--!strict
-- The cards of a single value, as the Monitor plugin shows its resources: a tile for each, or a line in the compact panel.

local cards = require("../lib/card.luau")
local cell = require("../ui/cell.luau")
local chart = require("../ui/chart.luau")
local context = require("./context.luau")
local headline = require("../ui/headline.luau")
local lit = require("../shared/lit.luau")
local meter = require("../ui/meter.luau")
local palette = require("../ui/palette.luau")
local readouts = require("../ui/readouts.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card
type Open = (card: Card) -> ()

export type Split = { singles: { Card }, others: { Card } }

local SPACE, TYPE = style.SPACE, style.TYPE
local TITLE, VALUE, FOOT = 18, 24, 34
local METER, SPARK_FILL = 12, 0.16
local TILE_WIDTH = 150 -- the least that a title and its detail need
local LINE, LINE_METER = 18, 10
local VALUE_WIDTH = 88
local MOST_VALUES = 12 -- of one card
local SINGLE: { [string]: boolean? } = { stat = true, gauge = true, bargauge = true }
local SCALED: { [string]: boolean? } = { gauge = true, bargauge = true }
local DETAIL_LEAST = 130 -- width of a tile that has room for more than its title

local M = {}

local function modelOf(self: Panel, card: Card): types.Model?
  local state = self.states[card.id]
  return if state then state.model else nil
end

local function kindOf(self: Panel, card: Card): string
  local model = modelOf(self, card)
  return if model then model.kind else cards.kind(card)
end

function M.isSeries(self: Panel, card: Card): boolean
  return kindOf(self, card) == "timeseries"
end

function M.isSingle(self: Panel, card: Card): boolean
  local isAlone = M.isSeries(self, card) and headline.count(self.states[card.id]) == 1
  -- What a card has to say or to ask needs the room of a card.
  return card.source.notice == nil and (SINGLE[kindOf(self, card)] == true or isAlone)
end

function M.split(self: Panel, list: { Card }): Split
  local split: Split = { singles = {}, others = {} }

  for _, card in list do
    table.insert(if M.isSingle(self, card) then split.singles else split.others, card)
  end

  return split
end

-- The value to look at first: the worst one, or the fullest when none is wrong.
local function worst(values: { headline.Headline }, isScaled: boolean): headline.Headline?
  local found = values[1]

  for _, value in values do
    local isFuller = isScaled and value.severity == found.severity and (value.progress or 0) > (found.progress or 0)

    if value.severity > found.severity or isFuller then
      found = value
    end
  end

  return found
end

local function shareOf(value: headline.Headline?, isScaled: boolean): number?
  return if value and isScaled then value.progress else nil
end

export type Size = { width: number, height: number }
type Foot = { width: number, height: number, color: string }

local function tileFoot(self: Panel, value: headline.Headline?, isScaled: boolean, foot: Foot): UiNode
  local width, height, color = foot.width, foot.height, foot.color
  local share = shareOf(value, isScaled)

  if value and share then
    local level: meter.Level =
      { share = share, color = palette.severity(value.severity, color), width = width, height = METER }
    return ui.row({ key = "foot", height = height, align = "end" }, { meter.level(self.look.meter, level) })
  end

  local segments = if value then value.segments else nil

  if value == nil or segments == nil or #segments == 0 then
    return ui.spacer({ key = "foot", height = height })
  end

  return chart.spark(segments, {
    width = width,
    height = height,
    buckets = value.buckets,
    color = color,
    reveal = 1,
    fill = SPARK_FILL,
    kind = self.look.chart,
  })
end

local function failure(state: types.CardState?): string?
  return if state and state.status == "error" then text.errorTitle(state.errorKind) else nil
end

-- The title, with the name of the value or its change beside it.
local function tileWords(self: Panel, card: Card, value: headline.Headline?, count: number, inner: number): { UiNode }
  local detail = if value and count > 1
    then ui.label({ text = value.name, fontSize = TYPE.dense, color = "on_surface_variant", maxLines = 1 })
    else (if value and self.look.hasDelta then readouts.delta(value.first, value.value) else nil)
  local hasDetail = detail ~= nil and inner >= DETAIL_LEAST and not style.isTextLarge()
  local words = {
    ui.label({
      text = cards.title(card),
      fontSize = TYPE.caption,
      fontWeight = "semibold",
      maxLines = 1,
      maxWidth = if hasDetail then inner * 0.62 else inner,
    }),
    ui.spacer({ flexGrow = 1 }),
  }

  if detail and hasDetail then
    table.insert(words, detail)
  end

  return words
end

function M.tile(self: Panel, card: Card, index: number, size: Size, open: Open): UiNode
  local width, height = size.width, size.height
  local look, state = self.look, self.states[card.id]
  local values = headline.list(state, MOST_VALUES)
  local isScaled = SCALED[kindOf(self, card)] == true
  local value = worst(values, isScaled)
  local inner = width - 2 * look.padding
  local canOpen = look.cardOpen ~= "none" and not self.board.isArranging
  local node = ui.column({
    key = `tile:{card.id}`,
    width = width,
    height = height,
    gap = SPACE.sm,
    padding = look.padding,
    radius = style.radius(look.corner),
    fill = style.cardFill(),
    border = if self.cursor == card.id
      then "primary"
      elseif look.hasOutline and style.hasCardBorders() then self.outline.color
      else nil,
    borderWidth = self.outline.width,
    clip = true,
    tooltip = failure(state),
    onClick = if canOpen
      then function()
        open(card)
      end
      else nil,
  }, {
    ui.row(
      { key = "title", height = style.text(TITLE), gap = SPACE.sm, align = "center" },
      tileWords(self, card, value, #values, inner)
    ),
    ui.row({ key = "value", height = style.text(VALUE), align = "center" }, {
      ui.label({
        text = if value then value.full elseif failure(state) then "!" else "–",
        fontSize = TYPE.header,
        fontWeight = "bold",
        color = if value then value.color else "on_surface_variant",
        maxLines = 1,
      }),
    }),
    tileFoot(self, value, isScaled, {
      width = inner,
      height = FOOT + height - M.tileHeight(self),
      color = palette.resource(index, look.palette),
    }),
  })

  return if canOpen then lit.on(`tile:{card.id}`, node, style.cardLit()) else node
end

function M.tileHeight(self: Panel): number
  return 2 * self.look.padding + style.text(TITLE) + style.text(VALUE) + FOOT + 2 * SPACE.sm
end

local function perRow(self: Panel, width: number, count: number): number
  local gap = self.look.gap
  return math.clamp((width + gap) // (style.text(TILE_WIDTH) + gap), 1, count)
end

function M.tilesHeight(self: Panel, width: number, count: number): number
  if count == 0 then
    return 0
  end

  local rows = math.ceil(count / perRow(self, width, count))
  return rows * M.tileHeight(self) + (rows - 1) * self.look.gap
end

function M.tiles(self: Panel, list: { Card }, width: number, open: Open): UiNode
  local gap, most = self.look.gap, perRow(self, width, #list)
  local rows: { UiNode } = {}

  for first = 1, #list, most do
    local count = math.min(#list - first + 1, most)
    local nodes: { UiNode } = {}

    for i = first, first + count - 1 do
      table.insert(
        nodes,
        M.tile(self, list[i], i, { width = (width - (count - 1) * gap) / count, height = M.tileHeight(self) }, open)
      )
    end

    table.insert(rows, ui.row({ key = `tiles{first}`, gap = gap }, nodes))
  end

  return ui.column({ key = "summary", width = width, height = M.tilesHeight(self, width, #list), gap = gap }, rows)
end

type Line = { card: Card, name: string, detail: string, value: headline.Headline?, share: number?, color: string }

local function linesOf(self: Panel, list: { Card }): { Line }
  local lines: { Line } = {}

  for i, card in list do
    local values = headline.list(self.states[card.id], MOST_VALUES)
    local isScaled = SCALED[kindOf(self, card)] == true
    local color = palette.resource(i, self.look.palette)
    local title = cards.title(card)

    if #values == 0 then
      table.insert(lines, { card = card, name = title, detail = failure(self.states[card.id]) or "", color = color })
    end

    for _, value in values do
      local isOne = #values == 1
      table.insert(lines, {
        card = card,
        name = if isOne then title else value.name,
        detail = if isOne then "" else title,
        value = value,
        share = shareOf(value, isScaled),
        color = palette.severity(value.severity, color),
      })
    end
  end

  return lines
end

local function lineHeight(line: Line): number
  return style.text(LINE) + (if line.share then SPACE.xs + LINE_METER else 0)
end

function M.linesHeight(self: Panel, list: { Card }): number
  local lines = linesOf(self, list)
  local height = 2 * self.look.padding + math.max(#lines - 1, 0) * SPACE.md

  for _, line in lines do
    height += lineHeight(line)
  end

  return if #lines > 0 then height else 0
end

local function drawLine(self: Panel, line: Line, index: number, width: number, open: Open): UiNode
  local value, share = line.value, line.share
  local children = {
    ui.row({ key = "words", height = style.text(LINE), gap = SPACE.sm, align = "center" }, {
      ui.label({ text = line.name, fontSize = TYPE.caption, fontWeight = "medium", maxLines = 1 }),
      ui.spacer({ flexGrow = 1 }),
      ui.label({ text = line.detail, fontSize = TYPE.dense, color = "on_surface_variant", maxLines = 1 }),
      cell.new("value", style.text(VALUE_WIDTH), "end", {
        text = if value then value.full else "–",
        fontSize = TYPE.caption,
        fontWeight = "semibold",
        color = if value then value.color else "on_surface_variant",
      }),
    }),
  }

  if share then
    local level: meter.Level = { share = share, color = line.color, width = width, height = LINE_METER }
    table.insert(children, meter.level(self.look.meter, level))
  end

  local node = ui.column({
    key = `line{index}`,
    height = lineHeight(line),
    gap = SPACE.xs,
    radius = style.radius(style.RADIUS.sm),
    onClick = function()
      open(line.card)
    end,
  }, children)

  return lit.on(`line{index}`, node)
end

function M.lines(self: Panel, list: { Card }, width: number, open: Open): UiNode
  local look = self.look
  local nodes: { UiNode } = {}

  for i, line in linesOf(self, list) do
    nodes[i] = drawLine(self, line, i, width - 2 * look.padding, open)
  end

  return ui.column({
    key = "summary",
    width = width,
    height = M.linesHeight(self, list),
    gap = SPACE.md,
    padding = look.padding,
    radius = style.radius(look.corner),
    fill = style.cardFill(),
    border = if look.hasOutline and style.hasCardBorders() then self.outline.color else nil,
    borderWidth = self.outline.width,
  }, nodes)
end

return table.freeze(M)
