--!strict
-- The home screen: cards in rows of equal height, on a grid of twelve.

local arrange = require("./arrange.luau")
local board = require("../shared/board.luau")
local cardView = require("./card.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local layout = require("../lib/layout.luau")
local style = require("../ui/style.luau")
local summary = require("./summary.luau")
local text = require("../ui/text.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card

-- What the screen will show, measured before it is drawn.
type Plan = {
  rows: { layout.Row },
  heights: { number }, -- of each row, frame included
  troubles: { [string]: Trouble? },
  height: number,
  singles: { Card }, -- in the summary
  before: number, -- how many rows stand above the summary
  free: board.Plan?, -- instead of the rows, once the user arranged the cards
}

-- A connection whose cards all fail for the same reason.
type Trouble = { connection: types.Connection, errorKind: string, card: Card }

local DROP_HEIGHT, DROP_REACH = 2, 48 -- the place after the last card, and how far it hears a drop
-- Errors of the connection and not of the card. One card alone still explains itself.
local SHARED_ERRORS: { [string]: boolean } = {
  auth = true,
  secret_missing = true,
  transport = true,
  no_connection = true,
}

local COMPACT_BODY = 116

local M = { END_HEIGHT = DROP_HEIGHT }

function M.columns(self: Panel): number
  local current: types.Layout? = if self.config then self.config.layout else nil

  if current == nil then
    return 2
  end

  return if self.isExpanded then current.wideColumns or 3 else current.columns
end

-- Narrower while the bar of the scroll needs its place.
function M.width(self: Panel): number
  return if self.isScrolling then kit.scrollRoom(self.width) else self.width
end

local function inOrder(config: types.PublishedConfig): { Card }
  local byId: { [string]: Card? } = {}

  for _, card in config.cards do
    byId[card.id] = card
  end

  local ordered: { Card } = {}

  for _, id in config.layout.order do
    local card = byId[id]

    if card then
      table.insert(ordered, card)
    end
  end

  return ordered
end

local function troublesOf(self: Panel, config: types.PublishedConfig): { [string]: Trouble? }
  local counts: { [string]: number? } = {}
  local found: { [string]: Trouble? } = {}

  for _, card in config.cards do
    local state = self.states[card.id]
    local kind = if state and state.model == nil then state.errorKind else nil
    local connection = context.findConnection(self, card.connection)

    if kind and SHARED_ERRORS[kind] and connection then
      counts[connection.id] = (counts[connection.id] or 0) + 1
      found[connection.id] = { connection = connection, errorKind = kind, card = card }
    end
  end

  for id, count in counts do
    if count < 2 then
      found[id] = nil
    end
  end

  return found
end

local function chromeOf(self: Panel, row: layout.Row): number
  local most = 0

  for _, placed in row.cards do
    most = math.max(most, cardView.chrome(placed.card, self.look))
  end

  return most
end

-- The compact panel begins with a chart, as the Monitor plugin does.
local function divide(self: Panel, config: types.PublishedConfig): ({ Card }, { Card }, number)
  local ordered = inOrder(config)
  local isCompact = self.source == "compact"

  if not isCompact and self.look.layout == "grid" then
    return {}, ordered, 0
  end

  local split = summary.split(self, ordered)
  local first = split.singles[1]
  local hasLead = isCompact and first ~= nil and summary.isSeries(self, first)

  if hasLead then
    table.insert(split.others, 1, table.remove(split.singles, 1) :: Card)
  end

  return split.singles, split.others, if hasLead then 1 else 0
end

local function summaryHeight(self: Panel, singles: { Card }): number
  return if self.source == "compact"
    then summary.linesHeight(self, singles)
    else summary.tilesHeight(self, M.width(self), #singles)
end

-- The same cards on the free grid, which begins with the rows until the user moves something.
local function freely(
  self: Panel,
  config: types.PublishedConfig,
  plan: Plan,
  room: number,
  actions: cardView.Actions
): Plan
  local start = arrange.saved(self) or arrange.fromRows(self, plan.singles, plan.rows, plan.heights)
  local banners = 0

  for _ in plan.troubles do
    banners += kit.BANNER_HEIGHT + self.look.gap
  end

  local size = { width = M.width(self), room = room - banners }
  local free = arrange.plan(self, inOrder(config), start, size, actions)
  plan.free, plan.height = free, free.height + banners

  return plan
end

local function usual(self: Panel, room: number): Plan
  local config, look = self.config, self.look

  if config == nil or #config.cards == 0 then
    return { rows = {}, heights = {}, troubles = {}, height = 0, singles = {}, before = 0 }
  end

  local isCompact = self.source == "compact"
  local singles, others, before = divide(self, config)
  local rows = layout.rows(others, {
    columns = M.columns(self),
    isWide = self.isExpanded,
    rowHeight = if isCompact then COMPACT_BODY else look.rowHeight,
    isStacked = isCompact,
    fillsAlone = #singles > 0, -- its neighbors may have gone to the summary
    fillsRows = look.fillsRows,
    draft = if self.sizing then self.sizing.draft else nil,
  })
  local troubles = troublesOf(self, config)
  local bodies = table.create(#rows) :: { number }
  local chromes = table.create(#rows) :: { number }
  local taken = math.max(0, #rows - 1) * look.gap + (if isCompact then style.CONTROL.sm + look.gap else 0)

  if #singles > 0 then
    taken += summaryHeight(self, singles) + look.gap
  end

  for _ in troubles do
    taken += kit.BANNER_HEIGHT + look.gap
  end

  for r, row in rows do
    bodies[r], chromes[r] = row.body, chromeOf(self, row)
    taken += chromes[r]
  end

  local shown = if look.panelHeight == "fit" then layout.fit(bodies, room - taken) else bodies
  local heights = table.create(#rows) :: { number }
  local total = taken

  for r, height in shown do
    heights[r] = height + chromes[r]
    total += height
  end

  local plan: Plan = {
    rows = rows,
    heights = heights,
    troubles = troubles,
    height = total,
    singles = singles,
    before = before,
  }

  return plan
end

-- `room` is what the screen leaves for the grid.
function M.plan(self: Panel, room: number, actions: cardView.Actions): Plan
  local plan = usual(self, room)

  if self.config and arrange.isActive(self) then
    plan = freely(self, self.config, plan, room, actions)
  end

  if self.source ~= "compact" then
    -- For the arrows.
    self.places = if plan.free then plan.free.places else arrange.fromRows(self, plan.singles, plan.rows, plan.heights)
  end

  return plan
end

function M.isEmpty(self: Panel): boolean
  local config = self.config
  return config == nil or #config.connections == 0 or #config.cards == 0
end

local function banner(self: Panel, trouble: Trouble, actions: cardView.Actions): UiNode
  local connection = trouble.connection
  local message = `{connection.name}: {text.errorTitle(trouble.errorKind)}`

  local retry = kit.button("retry", noctalia.tr("card.retry"), "refresh", "ghost", function()
    context.send(self, "card.refresh", { id = "all" })
  end)

  local fix = kit.button("fix", noctalia.tr("card.fix_connection"), "plug-connected", "outline", function()
    actions.fixConnection(trouble.card)
  end)

  return kit.banner(`trouble:{connection.id}`, message, "plug-connected-x", "error", M.width(self), { retry, fix })
end

-- Where a card dropped after the last one lands. It opens up under a card being dragged.
local function dropAtEnd(self: Panel, count: number, width: number, height: number, key: string): UiNode
  return ui.dropZone({
    key = key,
    accepts = { cardView.DRAG_TYPE },
    value = tostring(count),
    width = width,
    height = height,
    hitSlop = DROP_REACH,
    radius = self.look.corner, -- the host puts the corner scale on this one
    onDrop = function(payload, value)
      context.send(self, "layout.move", { id = payload, to = tonumber(value) })
    end,
  }, {})
end

local function drawRows(self: Panel, plan: Plan, actions: cardView.Actions): { UiNode }
  local gap = self.look.gap
  local width = M.width(self)
  local unit = (width + gap) / layout.UNITS
  local count = if self.config then #self.config.cards else 0
  local nodes: { UiNode } = {}
  local y = 0
  local order: { string } = if self.config then self.config.layout.order else {}

  for r, row in plan.rows do
    local x = 0
    local children: { UiNode } = {}

    for i, placed in row.cards do
      local slot: cardView.Slot = {
        index = table.find(order, placed.card.id) or 1,
        x = x,
        y = y,
        width = placed.units * unit - gap,
        height = plan.heights[r],
        row = row,
        place = i,
        unit = unit,
        isQuiet = plan.troubles[placed.card.connection] ~= nil,
      }
      table.insert(children, cardView.draw(self, placed.card, slot, actions))
      x += slot.width + gap
    end

    -- The hole at the end of the last row is a place to drop a card too.
    if r == #plan.rows and width - x > gap then
      table.insert(children, dropAtEnd(self, count, width - x, plan.heights[r], "hole"))
    end

    table.insert(nodes, ui.row({ key = `row{r}`, height = plan.heights[r], gap = gap, align = "start" }, children))
    y += plan.heights[r] + gap
  end

  return nodes
end

local function invitation(self: Panel, config: types.PublishedConfig?): UiNode
  local width = self.width

  if config == nil then
    return kit.empty("plug-connected", noctalia.tr("title"), noctalia.tr("panel.starting"), nil, width)
  end

  if #config.connections == 0 then
    local button = kit.button("connect", noctalia.tr("conn.new"), "plug-connected", "primary", function()
      context.go(self, "connection")
    end)

    local title, detail = noctalia.tr("panel.first_title"), noctalia.tr("panel.first_body")

    return kit.empty("chart-area-line", title, detail, button, width)
  end

  local button = kit.button("add-first", noctalia.tr("add.title"), "plus", "primary", function()
    context.go(self, "add")
  end)

  return kit.empty("layout-grid-add", noctalia.tr("panel.empty_title"), noctalia.tr("panel.empty_body"), button, width)
end

function M.draw(self: Panel, plan: Plan, actions: cardView.Actions): { UiNode }
  if M.isEmpty(self) then
    return { invitation(self, self.config) }
  end

  local nodes: { UiNode } = {}

  for _, trouble in plan.troubles do
    table.insert(nodes, banner(self, trouble, actions))
  end

  table.sort(nodes, function(a: UiNode, b: UiNode)
    return tostring(a.props.key) < tostring(b.props.key)
  end)

  if plan.free then
    table.insert(nodes, board.draw(self.board, plan.free))
    return nodes
  end

  local rows = drawRows(self, plan, actions)

  if #plan.singles > 0 then
    local draw = if self.source == "compact" then summary.lines else summary.tiles
    table.insert(rows, plan.before + 1, draw(self, plan.singles, M.width(self), actions.click))
  end

  table.move(rows, 1, #rows, #nodes + 1, nodes)

  if self.source == "compact" then
    table.insert(
      nodes,
      ui.button({
        key = "all",
        text = noctalia.tr("panel.open_dashboard"),
        variant = "outline",
        controlSize = "sm",
        fontSize = style.TYPE.dense,
        width = M.width(self),
        onClick = function()
          context.go(self, "dashboard")
        end,
      })
    )
  end

  return nodes
end

-- The place after the last card, under the grid. It is not part of the scroll, so it is always there.
function M.drawEnd(self: Panel): UiNode
  local count = if self.config then #self.config.cards else 0
  return dropAtEnd(self, count, self.width, DROP_HEIGHT, "drop-end")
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
