--!strict
-- Goes from card to card with the arrows, by where they are on the grid.

local bento = require("./bento.luau")

export type Direction = "Left" | "Right" | "Up" | "Down"

local CHORDS: { [string]: Direction? } = {
  ["ctrl+Left"] = "Left",
  ["ctrl+Right"] = "Right",
  ["ctrl+Up"] = "Up",
  ["ctrl+Down"] = "Down",
}
local ASIDE = 3 -- how much worse a cell to the side is than one ahead

local M = {}

function M.direction(chord: string): Direction?
  return CHORDS[chord]
end

-- In the order of reading.
local function first(places: bento.Places): string?
  local best: string? = nil

  for id, place in places do
    local other = if best then places[best] else nil

    if other == nil or place.y < other.y or (place.y == other.y and place.x < other.x) then
      best = id
    end
  end

  return best
end

local function apart(from: number, size: number, otherFrom: number, otherSize: number): number
  return math.max(otherFrom - (from + size), from - (otherFrom + otherSize), 0)
end

-- How far `to` is, or nil when it is not in that direction.
local function distance(from: bento.Place, to: bento.Place, direction: Direction): number?
  local across, down = apart(from.x, from.w, to.x, to.w), apart(from.y, from.h, to.y, to.h)

  if direction == "Left" or direction == "Right" then
    local isAhead = if direction == "Left" then to.x + to.w <= from.x else to.x >= from.x + from.w
    -- Between two that are as near, the one whose top is closer.
    return if isAhead then across + ASIDE * down + math.abs(to.y - from.y) / bento.MAX_ROWS else nil
  end

  local isAhead = if direction == "Up" then to.y + to.h <= from.y else to.y >= from.y + from.h
  return if isAhead then down + ASIDE * across + math.abs(to.x - from.x) / bento.MAX_ROWS else nil
end

-- The card to go to. It stays at the edge, and begins at the first one.
function M.next(places: bento.Places, current: string?, direction: Direction): string?
  local from = if current then places[current] else nil

  if from == nil then
    return first(places)
  end

  local best, least = current, math.huge

  for id, place in places do
    local far = if id == current then nil else distance(from, place, direction)

    if far and far < least then
      best, least = id, far
    end
  end

  return best
end

return table.freeze(M)
