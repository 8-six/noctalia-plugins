--!strict
-- The home screen: cards in rows of equal height. A row left with a hole gives it to its last card.

local cardView = require("./card.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local style = require("../ui/style.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card
type Row = { cards: { Card }, spans: { number }, used: number, height: number }

local GAP = 12

local M = {}

function M.columns(self: Panel): number
  local layout: types.Layout? = if self.config then self.config.layout else nil

  if layout == nil then
    return 2
  end

  return if self.isExpanded then layout.wideColumns or 3 else layout.columns
end

local function inOrder(config: types.PublishedConfig): { Card }
  local byId: { [string]: Card } = {}

  for _, card in config.cards do
    byId[card.id] = card
  end

  local ordered: { Card } = {}

  for _, id in config.layout.order do
    if byId[id] then
      table.insert(ordered, byId[id])
    end
  end

  return ordered
end

local function rowsOf(cards: { Card }, columns: number): { Row }
  local rows: { Row } = {}
  local row: Row = { cards = {}, spans = {}, used = 0, height = 0 }

  for _, card in cards do
    local span = math.min(card.span or 1, columns)

    if row.used + span > columns then
      row.spans[#row.spans] += columns - row.used
      table.insert(rows, row)
      row = { cards = {}, spans = {}, used = 0, height = 0 }
    end

    table.insert(row.cards, card)
    table.insert(row.spans, span)
    row.used += span
    row.height = math.max(row.height, cardView.height(card))
  end

  if #row.cards > 0 then
    table.insert(rows, row)
  end

  return rows
end

local function drawRows(self: Panel, config: types.PublishedConfig, actions: cardView.Actions): { UiNode }
  local columns = M.columns(self)
  local unit = (context.contentWidth(self) - (columns - 1) * GAP) / columns
  local nodes: { UiNode } = {}
  local y, index = 0, 0

  for r, row in rowsOf(inOrder(config), columns) do
    local x = 0
    local children: { UiNode } = {}

    for i, card in row.cards do
      index += 1
      local width = unit * row.spans[i] + GAP * (row.spans[i] - 1)
      local slot = { index = index, x = x, y = y, width = width, height = row.height }
      table.insert(children, cardView.draw(self, card, slot, actions))
      x += width + GAP
    end

    table.insert(nodes, ui.row({ key = `row{r}`, height = row.height, gap = GAP, align = "start" }, children))
    y += row.height + GAP
  end

  return nodes
end

function M.draw(self: Panel, actions: cardView.Actions): { UiNode }
  local config = self.config
  local width = context.contentWidth(self)

  if config == nil then
    return { kit.empty("plug-connected", noctalia.tr("title"), noctalia.tr("panel.starting"), nil, width) }
  end

  if #config.connections == 0 then
    local button = kit.button("connect", noctalia.tr("conn.new"), "plug-connected", "primary", function()
      context.go(self, "connection")
    end)

    return {
      kit.empty("chart-area-line", noctalia.tr("panel.first_title"), noctalia.tr("panel.first_body"), button, width),
    }
  end

  if #config.cards == 0 then
    local button = kit.button("add-first", noctalia.tr("add.title"), "plus", "primary", function()
      context.go(self, "add")
    end)

    return {
      kit.empty("layout-grid-add", noctalia.tr("panel.empty_title"), noctalia.tr("panel.empty_body"), button, width),
    }
  end

  local nodes = drawRows(self, config, actions)
  table.insert(nodes, ui.box({ key = "end", height = style.SPACE.xs }))

  return nodes
end

-- Is any card waiting for data or spinning?
function M.isLive(self: Panel): boolean
  for _, card in if self.config then self.config.cards else {} do
    if cardView.isLive(self, card) then
      return true
    end
  end

  return false
end

return table.freeze(M)
