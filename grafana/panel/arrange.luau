--!strict
-- The cards of the dashboard on the shared board, which begins with the rows until the user moves something.

local bento = require("../shared/bento.luau")
local board = require("../shared/board.luau")
local cardView = require("./card.luau")
local context = require("./context.luau")
local layout = require("../lib/layout.luau")
local style = require("../ui/style.luau")
local summary = require("./summary.luau")
local types = require("../lib/types.luau")

type Panel = context.Panel
type Card = types.Card

local SINGLE: bento.Least, CHART: bento.Least = { w = 2, h = 2 }, { w = 3, h = 3 }
local NEW_SINGLE, NEW_CHART = { w = 3, h = 2 }, { w = 6, h = 4 }
local TILE_ROWS = 2 -- up to this height, a single value is a tile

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
  return self.source ~= "compact" and (self.board.isArranging or M.saved(self) ~= nil)
end

local function lookOf(self: Panel): board.Look
  return {
    gap = self.look.gap,
    row = (summary.tileHeight(self) + self.look.gap) / TILE_ROWS,
    corner = style.radius(self.look.corner),
    slotCorner = style.radius(style.RADIUS.md),
  }
end

-- The cells the cards already take in the usual layout, so that arranging begins with what is on screen.
function M.fromRows(self: Panel, singles: { Card }, rows: { layout.Row }, heights: { number }): bento.Places
  local ids: { string } = {}

  for i, card in singles do
    ids[i] = card.id
  end

  local places = bento.line(ids, TILE_ROWS)
  local look = lookOf(self)
  local y = bento.rows(places)

  for r, row in rows do
    local h = math.max(CHART.h, math.round((heights[r] + look.gap) / look.row))
    local x = 0

    for _, placed in row.cards do
      places[placed.card.id] = { x = x, y = y, w = placed.units, h = h }
      x += placed.units
    end

    y += h
  end

  return places
end

local function itemOf(self: Panel, card: Card, index: number, actions: cardView.Actions): board.Item
  local isSingle = summary.isSingle(self, card)

  return {
    id = card.id,
    least = if isSingle then SINGLE else CHART,
    size = if isSingle then NEW_SINGLE else NEW_CHART,
    tools = {
      {
        key = "edit",
        glyph = "settings",
        tooltip = noctalia.tr("menu.edit"),
        run = function()
          actions.edit(card)
        end,
      },
      {
        key = "delete",
        glyph = "trash",
        tooltip = noctalia.tr("menu.delete"),
        run = function()
          actions.delete(card)
        end,
      },
    },
    draw = function(width, height, rows)
      if isSingle and rows <= TILE_ROWS then
        return summary.tile(self, card, index, { width = width, height = height }, actions.open)
      end

      return cardView.draw(self, card, {
        index = index,
        x = 0,
        y = 0,
        width = width,
        height = height,
        row = { cards = {}, used = 0, body = 0 },
        place = 0,
        unit = 1,
        isQuiet = false,
        isFree = true,
      }, actions)
    end,
  }
end

function M.plan(
  self: Panel,
  cards: { Card },
  start: bento.Places,
  size: { width: number, room: number },
  actions: cardView.Actions
): board.Plan
  local items: { board.Item } = {}
  local singles = 0

  for i, card in cards do
    singles += if summary.isSingle(self, card) then 1 else 0
    items[i] = itemOf(self, card, singles, actions)
  end

  return board.plan(self.board, items, start, lookOf(self), size)
end

local function put(self: Panel, places: bento.Places?)
  context.send(self, "layout.arrange", { places = places, isWide = self.isExpanded })
end

function M.reset(self: Panel)
  local before = M.saved(self)
  put(self, nil)

  if before then
    context.say(self, noctalia.tr("arrange.reset_done"), false, noctalia.tr("arrange.undo"), function()
      put(self, before)
    end)
  end
end

return table.freeze(M)
