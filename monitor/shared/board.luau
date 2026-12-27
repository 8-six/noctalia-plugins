--!strict
-- Cards on a free grid: each is dragged to a cell, resized by its corner, and has buttons of its own while arranging.

local bento = require("./bento.luau")
local hovers = require("./hover.luau")
local motion = require("./motion.luau")
local planedrag = require("./planedrag.luau")
local stack = require("./stack.luau")
local veil = require("./veil.luau")

export type Tool = { key: string, glyph: string, tooltip: string, run: () -> () }

export type Item = {
  id: string,
  least: bento.Least,
  size: bento.Least, -- until the user gives it another one
  tools: { Tool },
  draw: (width: number, height: number, rows: number) -> UiNode,
}

export type Look = {
  gap: number,
  row: number, -- pixels of a row, with its gap
  corner: number, -- of a card, after the shell's corner scale
  slotCorner: number,
}

-- A card being dragged to another cell, or resized by its corner.
export type Holding = {
  id: string,
  isResizing: boolean,
  axis: planedrag.Axis, -- the one to hear next
  from: { x: number?, y: number? }, -- where the pointer began
  moved: { x: number, y: number },
  base: bento.Places,
  draft: bento.Places,
  rows: number, -- on screen since it began, and the limit of the draft
  isTallest: boolean, -- the panel cannot grow past those rows
  isBlocked: boolean, -- where the pointer is, the cards would not fit
  isSaving: boolean?,
}

export type Board = {
  isArranging: boolean,
  holding: Holding?,
  hover: hovers.Hover,
  animator: motion.Animator,
  invalidate: () -> (),
  save: (places: bento.Places, onSaved: () -> ()) -> (),
}

export type Plan = {
  items: { Item },
  look: Look,
  places: bento.Places,
  rows: number, -- shown, with the free ones while arranging
  isTallest: boolean, -- the screen has no room for more
  unit: number, -- pixels of a column, with its gap
  width: number,
  height: number,
}

type Rect = { x: number, y: number, width: number, height: number }

local SPARE_ROWS = 2 -- free below the cards, which is how much one drag can make the panel grow
local GRIP, GRIP_REACH = 12, 24
local GRIP_INSET = 8
local TOOL, TOOL_GLYPH, TOOL_GAP, TOOL_INSET = 28, 15, 8, 8
local CURVE = 0.3 -- of the radius of a corner, that a square one needs to stay inside of it
local VISIBLE = 0.01
local HELD_OPACITY = 0.92
local SLOT_FILL = "on_surface/0.05"

local M = {}

function M.new(
  animator: motion.Animator,
  invalidate: () -> (),
  save: (places: bento.Places, onSaved: () -> ()) -> ()
): Board
  return {
    isArranging = false,
    hover = hovers.new(animator, invalidate),
    animator = animator,
    invalidate = invalidate,
    save = save,
  }
end

function M.toggle(self: Board)
  self.isArranging = not self.isArranging
  self.holding = nil
  hovers.clear(self.hover)
  self.invalidate()
end

-- Why the held card does not follow the pointer: the screen is full, or the panel grows only once it is released.
function M.obstacle(self: Board): ("full" | "grow")?
  local holding = self.holding

  if holding == nil or not holding.isBlocked then
    return nil
  end

  return if holding.isTallest then "full" else "grow"
end

-- `start` has the cells of the cards that have one. The others go to the first gap.
function M.plan(
  self: Board,
  items: { Item },
  start: bento.Places,
  look: Look,
  size: { width: number, room: number }
): Plan
  local places: bento.Places = {}
  local holding = self.holding

  for _, item in items do
    places[item.id] = start[item.id]
  end

  for _, item in items do
    if places[item.id] == nil then
      bento.add(places, item.id, item.size.w, item.size.h)
    end
  end

  local used = bento.rows(places)
  local most = math.max((size.room + look.gap) // look.row, used)
  local rows = if self.isArranging then math.min(used + SPARE_ROWS, most) else used

  if holding then
    -- The panel grows once the card is released: until then the plane under the pointer must not move.
    places, rows = holding.draft, holding.rows
  end

  return {
    items = items,
    look = look,
    places = places,
    rows = rows,
    isTallest = rows >= most,
    unit = (size.width + look.gap) / bento.COLUMNS,
    width = size.width,
    height = rows * look.row - look.gap,
  }
end

local function rectOf(plan: Plan, place: bento.Place): Rect
  return {
    x = place.x * plan.unit,
    y = place.y * plan.look.row,
    width = place.w * plan.unit - plan.look.gap,
    height = place.h * plan.look.row - plan.look.gap,
  }
end

local function draftOf(plan: Plan, holding: Holding): bento.Places
  local base, id = holding.base, holding.id
  local place = base[id]
  local columns, rows = holding.moved.x / plan.unit, holding.moved.y / plan.look.row

  if not holding.isResizing then
    return bento.move(base, id, place.x + columns, place.y + rows)
  end

  local least: { [string]: bento.Least } = {}

  for _, item in plan.items do
    least[item.id] = item.least
  end

  return bento.resize(base, id, place.w + columns, place.h + rows, function(other)
    return least[other]
  end)
end

local function hold(self: Board, plan: Plan, id: string, isResizing: boolean): Holding
  local rect = rectOf(plan, plan.places[id])
  local corner = { x = rect.x + rect.width - GRIP_REACH / 2, y = rect.y + rect.height - GRIP_REACH / 2 }
  local holding: Holding = {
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
local function isPress(plan: Plan, id: string, axis: planedrag.Axis, position: number): boolean
  local rect = rectOf(plan, plan.places[id])
  local corner = if axis == "x" then rect.x + rect.width else rect.y + rect.height

  return position >= corner - GRIP_REACH - 1 and position <= corner + 1
end

local function follow(holding: Holding, axis: planedrag.Axis, position: number)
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

local function drag(self: Board, plan: Plan, id: string, isResizing: boolean, axis: planedrag.Axis, position: number)
  if self.holding == nil and isResizing and not isPress(plan, id, axis, position) then
    return
  end

  local holding = self.holding or hold(self, plan, id, isResizing)

  if holding.id ~= id or holding.isResizing ~= isResizing or holding.isSaving then
    return
  end

  follow(holding, axis, position)
  local draft = draftOf(plan, holding)
  holding.isBlocked = bento.rows(draft) > holding.rows

  if not holding.isBlocked then
    holding.draft = draft
  end

  self.invalidate()
end

local function release(self: Board)
  local holding = self.holding

  if holding == nil or holding.isSaving then
    return
  end

  hovers.ask(self.hover, holding.id)

  if bento.isSame(holding.draft, holding.base) then
    self.holding = nil
  else
    holding.isSaving, holding.isBlocked = true, false
    holding.axis, holding.moved = "x", { x = 0, y = 0 }

    -- The new places stay on screen until the saved ones arrive.
    self.save(holding.draft, function()
      self.holding = nil
      self.invalidate()
    end)
  end

  self.invalidate()
end

local function heldBy(self: Board, id: string): Holding?
  local holding = self.holding
  return if holding and holding.id == id and not holding.isSaving then holding else nil
end

-- Where the card is drawn: under the pointer while it is held, and on its way to its cell otherwise.
local function shownRect(self: Board, plan: Plan, id: string): Rect
  local animator, holding = self.animator, heldBy(self, id)
  local rect = rectOf(plan, plan.places[id])

  if holding and not holding.isResizing then
    local from = rectOf(plan, holding.base[id])
    local x = math.clamp(from.x + holding.moved.x, 0, math.max(plan.width - rect.width, 0))
    local y = math.clamp(from.y + holding.moved.y, 0, math.max(plan.height - rect.height, 0))
    motion.enter(animator, `board:{id}:x`, x, x, motion.SPATIAL)
    motion.enter(animator, `board:{id}:y`, y, y, motion.SPATIAL)

    return { x = x, y = y, width = rect.width, height = rect.height }
  end

  rect.x = motion.value(animator, `board:{id}:x`, rect.x, motion.SPATIAL)
  rect.y = motion.value(animator, `board:{id}:y`, rect.y, motion.SPATIAL)

  return rect
end

-- One box per free cell. Those under a card would only shine through it.
local function slots(plan: Plan, layers: { UiNode })
  local isTaken: { [number]: boolean? } = {}

  for _, place in plan.places do
    for y = place.y, place.y + place.h - 1 do
      for x = place.x, place.x + place.w - 1 do
        isTaken[y * bento.COLUMNS + x] = true
      end
    end
  end

  for cell = 0, plan.rows * bento.COLUMNS - 1 do
    if isTaken[cell] then
      continue
    end

    local slot = ui.box({
      key = `slot{cell}`,
      width = plan.unit - plan.look.gap,
      height = plan.look.row - plan.look.gap,
      radius = plan.look.slotCorner,
      fill = SLOT_FILL,
    })
    table.insert(layers, stack.at(cell % bento.COLUMNS * plan.unit, cell // bento.COLUMNS * plan.look.row, slot))
  end
end

local function target(self: Board, plan: Plan, layers: { UiNode })
  local holding = self.holding

  if holding == nil or holding.isSaving then
    return
  end

  local rect = rectOf(plan, holding.draft[holding.id])
  local color = if holding.isBlocked and holding.isTallest then "error" else "primary"
  local box = ui.box({
    key = "target",
    width = rect.width,
    height = rect.height,
    radius = plan.look.corner,
    fill = `{color}/0.12`,
    border = color,
    borderWidth = 1,
  })
  table.insert(layers, stack.at(rect.x, rect.y, box))
end

local function hearing(self: Board, id: string): (string, string) -> ()
  return function(state, _key)
    if state == "true" then
      hovers.enter(self.hover, id)
    else
      hovers.leave(self.hover, id)
    end
  end
end

-- Over the card, so that they take nothing from it.
local function toolRow(self: Board, item: Item, width: number, opacity: number): UiNode
  local buttons: { UiNode } = {}

  for i, tool in item.tools do
    buttons[i] = ui.button({
      key = tool.key,
      glyph = tool.glyph,
      glyphSize = TOOL_GLYPH,
      width = TOOL,
      height = TOOL,
      variant = "default",
      tooltip = tool.tooltip,
      onClick = tool.run,
      onHover = hearing(self, item.id),
    })
  end

  return ui.row({
    key = `tools:{item.id}`,
    width = width,
    height = TOOL,
    gap = TOOL_GAP,
    onHover = hearing(self, item.id),
    opacity = opacity,
  }, buttons)
end

-- What lies over a card while arranging. The areas stay where the drag began, or the pointer would lose them.
local function handles(self: Board, plan: Plan, item: Item, shown: Rect, layers: { UiNode })
  local id, holding = item.id, heldBy(self, item.id)
  local rect = rectOf(plan, if holding then holding.base[id] else plan.places[id])

  local function area(key: string, x: number, y: number, width: number, height: number, isResizing: boolean): UiNode
    local node = planedrag.area({
      key = `{key}:{id}`,
      x = x,
      y = y,
      width = width,
      height = height,
      axis = if holding and holding.isResizing == isResizing then holding.axis else "x",
      onMove = function(axis, position)
        drag(self, plan, id, isResizing, axis, position)
      end,
      onRelease = function()
        release(self)
      end,
    })

    return node
  end

  local opacity = if holding then 0 else hovers.opacity(self.hover, id)
  local toolsWidth = #item.tools * (TOOL + TOOL_GAP) - TOOL_GAP
  local toolsX, toolsY = shown.x + shown.width - TOOL_INSET - toolsWidth, shown.y + TOOL_INSET

  if opacity > VISIBLE then
    -- Under the area that drags, which it would cover.
    local margin = math.min(math.ceil(plan.look.corner * CURVE), TOOL_INSET)
    local node = veil.draw({
      key = `veil:{id}`,
      width = 2 * TOOL_INSET + toolsWidth - margin,
      height = TOOL_INSET + TOOL - margin,
      opacity = opacity,
    })
    table.insert(layers, stack.at(toolsX - TOOL_INSET - veil.ACROSS, shown.y + margin, node))
  end

  -- Whatever lies over the catcher would keep the pointer from it.
  local isResizing = holding ~= nil and holding.isResizing

  if holding == nil or isResizing then
    local color = if isResizing then "primary" else "on_surface_variant"
    local mark = ui.row({ key = `mark:{id}`, width = GRIP, height = GRIP }, {
      ui.glyph({ name = "arrows-diagonal-2", size = GRIP, color = color }),
    })
    local inset = GRIP + GRIP_INSET
    table.insert(layers, stack.at(shown.x + shown.width - inset, shown.y + shown.height - inset, mark))
  end

  local isIn, rim = hovers.isIn(self.hover, id) or holding ~= nil, hovers.RIM
  local catcher = ui.row(
    { key = `catcher:{id}`, width = rect.width, height = rect.height, padding = rim, onHover = hearing(self, id) },
    if isIn
      then {
        area("move", rect.x + rim, rect.y + rim, rect.width - 2 * rim, rect.height - 2 * rim, false),
      }
      else {}
  )
  table.insert(layers, stack.at(rect.x, rect.y, catcher))

  if isIn then
    local right, bottom = rect.x + rect.width - GRIP_REACH, rect.y + rect.height - GRIP_REACH
    table.insert(layers, stack.at(right, bottom, area("size", right, bottom, GRIP_REACH, GRIP_REACH, true)))
  end

  if opacity > VISIBLE then
    table.insert(layers, stack.at(toolsX, toolsY, toolRow(self, item, toolsWidth, opacity)))
  end
end

function M.draw(self: Board, plan: Plan): UiNode
  local layers: { UiNode } = {}
  local held: UiNode? = nil
  local rects: { [string]: Rect } = {}

  if self.isArranging then
    slots(plan, layers)
    target(self, plan, layers)
  end

  for _, item in plan.items do
    local rect = shownRect(self, plan, item.id)
    rects[item.id] = rect
    local node = ui.row({ key = `place:{item.id}`, width = rect.width, height = rect.height, align = "start" }, {
      item.draw(rect.width, rect.height, plan.places[item.id].h),
    })
    stack.at(rect.x, rect.y, node)
    node.props.opacity = 1

    if heldBy(self, item.id) then
      node.props.opacity = HELD_OPACITY
      node.props.fill, node.props.radius = "surface", plan.look.corner
      held = node
    else
      table.insert(layers, node)
    end
  end

  if held then
    table.insert(layers, held)
  end

  if self.isArranging then
    for _, item in plan.items do
      handles(self, plan, item, rects[item.id], layers)
    end
  end

  local node = stack.new(plan.width, math.max(plan.height, 1), layers, "board")

  if self.isArranging then
    -- Between the cards.
    node.props.onHover = function(state: string, _key: string)
      if state == "true" and self.holding == nil then
        hovers.clear(self.hover)
      end
    end
  end

  return node
end

return table.freeze(M)
