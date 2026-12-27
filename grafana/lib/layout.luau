--!strict
-- Where the cards go: widths on a grid of twelve, rows, and heights that fit the screen. No drawing.

local types = require("./types.luau")

type Card = types.Card

export type Row = { cards: { Placed }, used: number, body: number }

-- What an edge being dragged changes before it is saved.
export type Draft = {
  units: { [string]: number? },
  bodies: { [string]: number? },
}

export type Options = {
  columns: number, -- how many cards of span 1 share a row
  isWide: boolean, -- the expanded panel keeps its own widths
  rowHeight: number, -- body of a card of medium height
  fillsRows: boolean,
  fillsAlone: boolean?, -- also a card with a row for itself
  isStacked: boolean?, -- one card in each row, whatever it asks for
  draft: Draft?,
}

type Placed = { card: Card, units: number }

type Resized = {
  shown: { [string]: number? }, -- while the edge is held
  final: { [string]: number? }, -- once it is released
  isPushing: boolean, -- the next card goes to another row
}

local UNITS, MIN_UNITS, DEFAULT_COLUMNS = 12, 3, 2
local MIN_BODY, MAX_BODY, BODY_STEP = 72, 1200, 8
local FIT_BODY = 112 -- the least a row shrinks to on its own
local SHARES: { [string]: number? } = { sm = 0.5, md = 1, lg = 1.63 }

local M = { UNITS = UNITS, MIN_UNITS = MIN_UNITS, MIN_BODY = MIN_BODY, FIT_BODY = FIT_BODY }

function M.clampUnits(units: number): number
  return math.clamp(math.floor(units + 0.5), MIN_UNITS, UNITS)
end

function M.clampBody(height: number): number
  return math.clamp(math.floor(height / BODY_STEP + 0.5) * BODY_STEP, MIN_BODY, MAX_BODY)
end

-- The width the user dragged, or nil when it follows the span.
local function ownUnits(card: Card, options: Options): number?
  local draft = if options.draft then options.draft.units[card.id] else nil

  if draft then
    return draft
  end

  local size = card.size

  if size == nil then
    return nil
  end

  return if options.isWide then size.wide else size.compact
end

-- How many twelfths of a row a card asks for.
function M.widthOf(card: Card, options: Options): number
  if options.isStacked then
    return UNITS
  end

  local own = ownUnits(card, options)

  if own then
    return M.clampUnits(own)
  end

  local columns = if options.columns > 0 then options.columns else DEFAULT_COLUMNS

  return math.max(MIN_UNITS, math.min(card.span or 1, columns) * UNITS // columns)
end

function M.body(card: Card, options: Options): number
  local own = (if options.draft then options.draft.bodies[card.id] else nil) or card.bodyHeight

  if own then
    return M.clampBody(own)
  end

  return math.max(MIN_BODY, math.floor(options.rowHeight * (SHARES[card.height or "md"] or 1)))
end

-- A row left with a hole gives it to its last card. A card alone keeps its width, unless the options say
-- otherwise, and so does a row whose widths the user chose.
local function fill(row: Row, options: Options)
  local least = if options.fillsAlone then 1 else 2

  if not options.fillsRows or #row.cards < least or row.used >= UNITS then
    return
  end

  for _, placed in row.cards do
    if ownUnits(placed.card, options) then
      return
    end
  end

  local last = row.cards[#row.cards]
  last.units += UNITS - row.used
  row.used = UNITS
end

function M.rows(cards: { Card }, options: Options): { Row }
  local rows: { Row } = {}
  local row: Row = { cards = {}, used = 0, body = 0 }

  for _, card in cards do
    local units = M.widthOf(card, options)

    if row.used + units > UNITS then
      table.insert(rows, row)
      row = { cards = {}, used = 0, body = 0 }
    end

    table.insert(row.cards, { card = card, units = units })
    row.used += units
    row.body = math.max(row.body, M.body(card, options))
  end

  if #row.cards > 0 then
    table.insert(rows, row)
  end

  for _, filled in rows do
    fill(filled, options)
  end

  return rows
end

-- The right edge of a card moves to `wanted` units. The next card gives up its room first; when it
-- has none left, it goes to another row.
function M.resizeWidth(row: Row, index: number, wanted: number): Resized
  local units: { [string]: number? } = {}
  local before, after = 0, 0

  for i, placed in row.cards do
    units[placed.card.id] = placed.units

    if i < index then
      before += placed.units
    elseif i > index + 1 then
      after += placed.units
    end
  end

  local card, following = row.cards[index], row.cards[index + 1]
  local target = math.clamp(M.clampUnits(wanted), MIN_UNITS, math.max(MIN_UNITS, UNITS - before))
  units[card.card.id] = target

  if following == nil then
    return { shown = units, final = units, isPushing = false }
  end

  local left = math.max(MIN_UNITS, card.units + following.units - target)
  units[following.card.id] = left

  if before + target + left + after <= UNITS then
    return { shown = units, final = units, isPushing = false }
  end

  -- What fits is what shows; what was asked for waits for the release.
  local final = table.clone(units)
  final[following.card.id] = following.units
  units[card.card.id] = UNITS - before - MIN_UNITS - after
  units[following.card.id] = MIN_UNITS

  return { shown = units, final = final, isPushing = true }
end

-- What `room` leaves for each unit of the rows that can still shrink.
local function share(bodies: { number }, floors: { number }, isFixed: { [number]: boolean }, room: number): number
  local flexible, left = 0, room

  for i, body in bodies do
    if isFixed[i] then
      left -= floors[i]
    else
      flexible += body
    end
  end

  return if flexible > 0 then math.clamp(left / flexible, 0, 1) else 0
end

-- Heights that add up to `room` at most. Rows shrink in proportion, down to where a chart can still be
-- read. When even that is too tall the grid scrolls anyway, so every row keeps its own height.
function M.fit(bodies: { number }, room: number): { number }
  local floors = table.create(#bodies) :: { number }
  local least = 0

  for i, body in bodies do
    floors[i] = math.min(body, FIT_BODY)
    least += floors[i]
  end

  if least > room then
    return bodies
  end

  local isFixed: { [number]: boolean } = {}
  local factor = share(bodies, floors, isFixed, room)
  local hasChanged = true

  while hasChanged do
    hasChanged = false

    for i, body in bodies do
      if not isFixed[i] and body * factor < floors[i] then
        isFixed[i] = true
        hasChanged = true
      end
    end

    factor = share(bodies, floors, isFixed, room)
  end

  local fitted = table.create(#bodies) :: { number }

  for i, body in bodies do
    fitted[i] = if isFixed[i] then floors[i] else math.floor(body * factor)
  end

  return fitted
end

return table.freeze(M)
