--!strict
-- Arranging the cards: each is dragged to a cell, resized by its corner, and has a button for its settings.

local bento = require("../lib/bento.luau")
local cardView = require("./card.luau")
local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local layout = require("../lib/layout.luau")
local motion = require("../ui/motion.luau")
local palette = require("../ui/palette.luau")
local planedrag = require("../ui/planedrag.luau")
local stack = require("../ui/stack.luau")
local style = require("../ui/style.luau")
local summary = require("./summary.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card

export type Plan = {
  places: bento.Places,
  cards: { Card },
  rows: number, -- shown, with the free ones while arranging
  isTallest: boolean, -- the screen has no room for more
  unit: number, -- pixels of a column, with its gap
  row: number, -- and of a row
  height: number,
}

type Rect = { x: number, y: number, width: number, height: number }

local SPARE_ROWS = 2 -- free below the cards, which is how much one drag can make the panel grow
local SINGLE: bento.Least, CHART: bento.Least = { w = 2, h = 2 }, { w = 3, h = 3 }
local NEW_SINGLE, NEW_CHART = { w = 3, h = 2 }, { w = 6, h = 4 }
local TILE_ROWS = 2 -- up to this height, a single value is a tile
local MOST_TILES = 6 -- in a row
local GRIP, GRIP_REACH = 12, 24
local TOOL = style.CONTROL.sm
local HELD_OPACITY = 0.92

local M = {}

function M.saved(self: Panel): bento.Places?
  local current = if self.config then self.config.layout else nil

  if current == nil then
    return nil
  end

  return if self.isExpanded then current.widePlaces else current.places
end

-- Does the free grid replace the rows?
function M.isActive(self: Panel): boolean
  return self.source ~= "compact" and (self.isArranging or M.saved(self) ~= nil)
end

local function rowHeight(self: Panel): number
  return (summary.tileHeight(self) + self.look.gap) / TILE_ROWS
end

-- The cells the cards already take in the usual layout, so that arranging begins with what is on screen.
function M.fromRows(self: Panel, singles: { Card }, rows: { layout.Row }, heights: { number }): bento.Places
  local places: bento.Places = {}
  local y = 0

  for first = 1, #singles, MOST_TILES do
    local count = math.min(#singles - first + 1, MOST_TILES)
    local x = 0

    for i = 0, count - 1 do
      local w = bento.COLUMNS // count + (if i < bento.COLUMNS % count then 1 else 0)
      places[singles[first + i].id] = { x = x, y = y, w = w, h = TILE_ROWS }
      x += w
    end

    y += TILE_ROWS
  end

  for r, row in rows do
    local h = math.max(CHART.h, math.round((heights[r] + self.look.gap) / rowHeight(self)))
    local x = 0

    for _, placed in row.cards do
      places[placed.card.id] = { x = x, y = y, w = placed.units, h = h }
      x += placed.units
    end

    y += h
  end

  return places
end

function M.plan(self: Panel, cards: { Card }, start: bento.Places, width: number, room: number): Plan
  local places: bento.Places = {}
  local holding = self.holding

  for _, card in cards do
    places[card.id] = start[card.id]
  end

  for _, card in cards do
    if places[card.id] == nil then
      local size = if summary.isSingle(self, card) then NEW_SINGLE else NEW_CHART
      bento.add(places, card.id, size.w, size.h)
    end
  end

  local row = rowHeight(self)
  local used = bento.rows(places)
  local most = math.max((room + self.look.gap) // row, used)
  local rows = if self.isArranging then math.min(used + SPARE_ROWS, most) else used

  if holding then
    -- The panel grows once the card is released: until then the plane under the pointer must not move.
    places, rows = holding.draft, holding.rows
  end

  return {
    places = places,
    cards = cards,
    rows = rows,
    isTallest = rows >= most,
    unit = (width + self.look.gap) / bento.COLUMNS,
    row = row,
    height = rows * row - self.look.gap,
  }
end

local function rectOf(self: Panel, plan: Plan, place: bento.Place): Rect
  local gap = self.look.gap

  return {
    x = place.x * plan.unit,
    y = place.y * plan.row,
    width = place.w * plan.unit - gap,
    height = place.h * plan.row - gap,
  }
end

local function draftOf(self: Panel, plan: Plan, holding: context.Holding): bento.Places
  local base, id = holding.base, holding.id
  local place = base[id]
  local columns, rows = holding.moved.x / plan.unit, holding.moved.y / plan.row

  if not holding.isResizing then
    return bento.move(base, id, place.x + columns, place.y + rows)
  end

  local byId: { [string]: Card? } = {}

  for _, card in plan.cards do
    byId[card.id] = card
  end

  return bento.resize(base, id, place.w + columns, place.h + rows, function(other)
    local card = byId[other]
    return if card and summary.isSingle(self, card) then SINGLE else CHART
  end)
end

local function hold(self: Panel, plan: Plan, id: string, isResizing: boolean): context.Holding
  local rect = rectOf(self, plan, plan.places[id])
  local corner = { x = rect.x + rect.width - GRIP_REACH / 2, y = rect.y + rect.height - GRIP_REACH / 2 }
  local holding: context.Holding = {
    id = id,
    isResizing = isResizing,
    axis = "x",
    -- The first report of the second axis comes late. A corner is small enough to know where it was pressed.
    from = if isResizing then { x = corner.x, y = corner.y } else {},
    moved = { x = 0, y = 0 },
    base = plan.places,
    draft = plan.places,
    rows = plan.rows,
    isTallest = plan.isTallest,
    isBlocked = false,
  }
  self.holding = holding

  return holding
end

-- The wheel moves a slider too, from wherever it was. A press on the corner is always inside of it.
local function isPress(self: Panel, plan: Plan, id: string, axis: planedrag.Axis, position: number): boolean
  local rect = rectOf(self, plan, plan.places[id])
  local corner = if axis == "x" then rect.x + rect.width else rect.y + rect.height

  return position >= corner - GRIP_REACH - 1 and position <= corner + 1
end

local function follow(holding: context.Holding, axis: planedrag.Axis, position: number)
  if axis == "x" then
    holding.from.x = holding.from.x or position
    holding.moved.x = position - (holding.from.x or position)
    holding.axis = "y"
  else
    holding.from.y = holding.from.y or position
    holding.moved.y = position - (holding.from.y or position)
    holding.axis = "x"
  end
end

local function drag(self: Panel, plan: Plan, id: string, isResizing: boolean, axis: planedrag.Axis, position: number)
  if self.holding == nil and isResizing and not isPress(self, plan, id, axis, position) then
    return
  end

  local holding = self.holding or hold(self, plan, id, isResizing)

  if holding.id ~= id or holding.isResizing ~= isResizing or holding.isSaving then
    return
  end

  follow(holding, axis, position)
  local draft = draftOf(self, plan, holding)
  holding.isBlocked = bento.rows(draft) > holding.rows

  if not holding.isBlocked then
    holding.draft = draft
  end

  context.invalidate(self)
end

local function release(self: Panel)
  local holding = self.holding

  if holding == nil or holding.isSaving then
    return
  end

  if bento.isSame(holding.draft, holding.base) then
    self.holding = nil
  else
    holding.isSaving, holding.isBlocked = true, false
    holding.axis, holding.moved = "x", { x = 0, y = 0 }

    -- The new places stay on screen until the saved ones arrive.
    context.send(self, "layout.arrange", { places = holding.draft, isWide = self.isExpanded }, function(reply)
      self.holding = nil

      if not reply.ok then
        context.sayFailure(self, reply)
      end

      context.invalidate(self)
    end)
  end

  context.invalidate(self)
end

function M.reset(self: Panel)
  context.send(self, "layout.arrange", { isWide = self.isExpanded })
end

function M.toggle(self: Panel)
  self.isArranging = not self.isArranging
  self.holding, self.menuFor = nil, nil
  context.invalidate(self)
end

local function heldBy(self: Panel, id: string): context.Holding?
  local holding = self.holding
  return if holding and holding.id == id and not holding.isSaving then holding else nil
end

-- Where the card is drawn: under the pointer while it is held, and on its way to its cell otherwise.
local function shownRect(self: Panel, plan: Plan, id: string): Rect
  local animator, holding = self.animator, heldBy(self, id)
  local rect = rectOf(self, plan, plan.places[id])

  if holding and not holding.isResizing then
    local from = rectOf(self, plan, holding.base[id])
    local width = bento.COLUMNS * plan.unit - self.look.gap
    local x = math.clamp(from.x + holding.moved.x, 0, width - rect.width)
    local y = math.clamp(from.y + holding.moved.y, 0, math.max(plan.height - rect.height, 0))
    motion.enter(animator, `bento:{id}:x`, x, x, motion.SPATIAL)
    motion.enter(animator, `bento:{id}:y`, y, y, motion.SPATIAL)

    return { x = x, y = y, width = rect.width, height = rect.height }
  end

  rect.x = motion.value(animator, `bento:{id}:x`, rect.x, motion.SPATIAL)
  rect.y = motion.value(animator, `bento:{id}:y`, rect.y, motion.SPATIAL)

  return rect
end

local function guides(self: Panel, plan: Plan, layers: { UiNode })
  for i = 0, bento.COLUMNS - 1 do
    local guide = ui.box({
      key = `guide{i}`,
      width = plan.unit - self.look.gap,
      height = plan.height,
      radius = style.softened(style.SPACE.xs),
      fill = "on_surface/0.03",
    })
    table.insert(layers, stack.at(i * plan.unit, 0, guide))
  end
end

local function target(self: Panel, plan: Plan, layers: { UiNode })
  local holding = self.holding

  if holding == nil or holding.isSaving then
    return
  end

  local rect = rectOf(self, plan, holding.draft[holding.id])
  local color = if holding.isBlocked and holding.isTallest then "error" else "primary"
  local box = ui.box({
    key = "target",
    width = rect.width,
    height = rect.height,
    radius = style.radius(self.look.corner),
    fill = palette.alpha(color, 0.12),
    border = color,
    borderWidth = style.LINE,
  })
  table.insert(layers, stack.at(rect.x, rect.y, box))
end

local function drawCard(
  self: Panel,
  card: Card,
  index: number,
  rect: Rect,
  rows: number,
  actions: cardView.Actions
): UiNode
  if rows <= TILE_ROWS and summary.isSingle(self, card) then
    return summary.tile(self, card, index, rect.width, rect.height, actions.open)
  end

  return cardView.draw(self, card, {
    index = index,
    x = 0,
    y = 0,
    width = rect.width,
    height = rect.height,
    row = { cards = {}, used = 0, body = 0 },
    place = 0,
    unit = 1,
    isQuiet = false,
    isFree = true,
  }, actions)
end

local function tools(card: Card, actions: cardView.Actions): UiNode
  return ui.row({
    key = `tools:{card.id}`,
    width = 2 * TOOL,
    height = TOOL,
    radius = style.radius(style.RADIUS.md),
    fill = "surface_container_highest",
  }, {
    kit.iconButton("edit", "settings", noctalia.tr("menu.edit"), function()
      actions.edit(card)
    end),
    kit.iconButton("delete", "trash", noctalia.tr("menu.delete"), function()
      actions.delete(card)
    end),
  })
end

-- What lies over a card while arranging. The areas stay where the drag began, or the pointer would lose them.
local function handles(self: Panel, plan: Plan, card: Card, shown: Rect, actions: cardView.Actions, layers: { UiNode })
  local id, holding = card.id, heldBy(self, card.id)
  local rect = rectOf(self, plan, if holding then holding.base[id] else plan.places[id])
  local axis: planedrag.Axis = if holding then holding.axis else "x"

  local function area(key: string, x: number, y: number, width: number, height: number, isResizing: boolean): UiNode
    return stack.at(
      x,
      y,
      planedrag.area({
        key = `{key}:{id}`,
        x = x,
        y = y,
        width = width,
        height = height,
        axis = if holding and holding.isResizing == isResizing then axis else "x",
        onMove = function(heard, position)
          drag(self, plan, id, isResizing, heard, position)
        end,
        onRelease = function()
          release(self)
        end,
      })
    )
  end

  table.insert(layers, area("move", rect.x, rect.y, rect.width, rect.height, false))

  local isResizing = holding ~= nil and holding.isResizing
  local grip = ui.glyph({
    key = `grip:{id}`,
    name = "arrows-diagonal-2",
    size = GRIP,
    color = if isResizing then "primary" else "on_surface_variant",
  })
  local inset = GRIP_REACH - (GRIP_REACH - GRIP) / 2

  if holding == nil or isResizing then
    local mark = ui.row({ key = `mark:{id}`, width = GRIP, height = GRIP }, { grip })
    table.insert(layers, stack.at(shown.x + shown.width - inset, shown.y + shown.height - inset, mark))
  end

  local right, bottom = rect.x + rect.width - GRIP_REACH, rect.y + rect.height - GRIP_REACH
  table.insert(layers, area("size", right, bottom, GRIP_REACH, GRIP_REACH, true))

  if holding == nil then
    local x = shown.x + shown.width - 2 * TOOL - style.SPACE.xs
    table.insert(layers, stack.at(x, shown.y + style.SPACE.xs, tools(card, actions)))
  end
end

function M.draw(self: Panel, plan: Plan, width: number, actions: cardView.Actions): UiNode
  local layers: { UiNode } = {}
  local held: UiNode? = nil
  local singles = 0
  local rects: { [string]: Rect } = {}

  if self.isArranging then
    guides(self, plan, layers)
    target(self, plan, layers)
  end

  for _, card in plan.cards do
    local rect = shownRect(self, plan, card.id)
    rects[card.id] = rect
    singles += if summary.isSingle(self, card) then 1 else 0
    local node = drawCard(self, card, singles, rect, plan.places[card.id].h, actions)
    node = ui.row({ key = `place:{card.id}`, width = rect.width, height = rect.height, align = "start" }, { node })
    stack.at(rect.x, rect.y, node)

    node.props.opacity = if heldBy(self, card.id) then HELD_OPACITY else 1

    if heldBy(self, card.id) then
      node.props.fill, node.props.radius = "surface", style.radius(self.look.corner)
      held = node
    else
      table.insert(layers, node)
    end
  end

  if held then
    table.insert(layers, held)
  end

  if self.isArranging then
    for _, card in plan.cards do
      handles(self, plan, card, rects[card.id], actions, layers)
    end
  end

  return stack.new(width, math.max(plan.height, 1), layers, "bento")
end

return table.freeze(M)
