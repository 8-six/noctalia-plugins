--!strict
-- A free grid: each card has a cell, a width and a height. Cards never overlap and fall upwards.

export type Place = { x: number, y: number, w: number, h: number }
export type Places = { [string]: Place }
export type Least = { w: number, h: number }

local COLUMNS, MAX_ROWS = 12, 60
local MOST_IN_LINE = 6

local M = { COLUMNS = COLUMNS, MAX_ROWS = MAX_ROWS }

local function overlaps(a: Place, b: Place): boolean
  return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

function M.copy(places: Places): Places
  local copied: Places = {}

  for id, place in places do
    copied[id] = table.clone(place)
  end

  return copied
end

function M.rows(places: Places): number
  local most = 0

  for _, place in places do
    most = math.max(most, place.y + place.h)
  end

  return most
end

function M.isSame(a: Places, b: Places): boolean
  for id, place in a do
    local other = b[id]

    if other == nil or place.x ~= other.x or place.y ~= other.y or place.w ~= other.w or place.h ~= other.h then
      return false
    end
  end

  return true
end

local function collision(places: Places, id: string, place: Place): string?
  for other, taken in places do
    if other ~= id and overlaps(place, taken) then
      return other
    end
  end

  return nil
end

-- From the top to the bottom, and `first` before the others that begin at the same height.
local function sorted(places: Places, first: string?): { string }
  local ids: { string } = {}

  for id in places do
    table.insert(ids, id)
  end

  table.sort(ids, function(a, b)
    local one, two = places[a], places[b]

    if one.y ~= two.y then
      return one.y < two.y
    elseif a == first or b == first then
      return a == first
    end

    return if one.x ~= two.x then one.x < two.x else a < b
  end)

  return ids
end

-- From the top down, every card falls upwards until it touches another one. So one dragged past the top of
-- another lands below it. `first` was put where it is by the user.
local function settle(places: Places, first: string?): Places
  local settled: Places = {}

  for _, id in sorted(places, first) do
    local place = table.clone(places[id])

    while place.y > 0 do
      place.y -= 1

      if collision(settled, id, place) then
        place.y += 1
        break
      end
    end

    while collision(settled, id, place) do
      place.y += 1
    end

    settled[id] = place
  end

  return settled
end

-- A card that is mostly covered, and fits where the moved one was, changes places with it.
local function swap(places: Places, id: string, old: Place)
  local moved = places[id]

  for other, taken in places do
    if other ~= id and overlaps(moved, taken) then
      local across = math.min(moved.x + moved.w, taken.x + taken.w) - math.max(moved.x, taken.x)
      local down = math.min(moved.y + moved.h, taken.y + taken.h) - math.max(moved.y, taken.y)
      local target: Place = { x = old.x, y = old.y, w = taken.w, h = taken.h }
      local isCovered = 2 * across * down >= taken.w * taken.h
      local isFitting = taken.w <= old.w and taken.h <= old.h

      if isCovered and isFitting and not overlaps(target, moved) and collision(places, other, target) == nil then
        places[other] = target
      end
    end
  end
end

function M.move(places: Places, id: string, x: number, y: number): Places
  local moved = M.copy(places)
  local place = moved[id]
  local old = table.clone(place)
  place.x = math.clamp(math.round(x), 0, COLUMNS - place.w)
  place.y = math.clamp(math.round(y), 0, MAX_ROWS)
  swap(moved, id, old)

  return settle(moved, id)
end

-- The neighbors on the right give up their width before they are pushed down.
local function squeeze(places: Places, id: string, leastOf: (id: string) -> Least)
  local place = places[id]
  local edge = place.x + place.w

  for other, taken in places do
    local left = taken.x + taken.w - edge

    if other ~= id and overlaps(place, taken) and taken.x > place.x and left >= leastOf(other).w then
      taken.x, taken.w = edge, left
    end
  end
end

function M.resize(places: Places, id: string, w: number, h: number, leastOf: (id: string) -> Least): Places
  local resized = M.copy(places)
  local place, least = resized[id], leastOf(id)
  place.w = math.clamp(math.round(w), least.w, COLUMNS - place.x)
  place.h = math.clamp(math.round(h), least.h, MAX_ROWS)
  squeeze(resized, id, leastOf)

  return settle(resized, id)
end

-- Cards side by side, as wide as each other as the columns allow.
function M.line(ids: { string }, h: number): Places
  local places: Places = {}

  for first = 1, #ids, MOST_IN_LINE do
    local count = math.min(#ids - first + 1, MOST_IN_LINE)
    local x = 0

    for i = 0, count - 1 do
      local w = COLUMNS // count + (if i < COLUMNS % count then 1 else 0)
      places[ids[first + i]] = { x = x, y = first // MOST_IN_LINE * h, w = w, h = h }
      x += w
    end
  end

  return places
end

-- Puts a card into the first gap that has room for it.
function M.add(places: Places, id: string, w: number, h: number)
  for y = 0, M.rows(places) do
    for x = 0, COLUMNS - w do
      local place: Place = { x = x, y = y, w = w, h = h }

      if collision(places, id, place) == nil then
        places[id] = place
        return
      end
    end
  end
end

-- Only what can be drawn, whatever the file says: nil when nothing was arranged.
function M.normalize(raw: any): Places?
  if type(raw) ~= "table" then
    return nil
  end

  local places: Places = {}

  for id, saved in raw do
    if type(id) == "string" and type(saved) == "table" then
      local w = math.clamp(math.floor(tonumber(saved.w) or COLUMNS), 1, COLUMNS)

      places[id] = {
        x = math.clamp(math.floor(tonumber(saved.x) or 0), 0, COLUMNS - w),
        y = math.clamp(math.floor(tonumber(saved.y) or 0), 0, MAX_ROWS),
        w = w,
        h = math.clamp(math.floor(tonumber(saved.h) or 4), 1, MAX_ROWS),
      }
    end
  end

  return if next(places) then settle(places) else nil
end

return table.freeze(M)
