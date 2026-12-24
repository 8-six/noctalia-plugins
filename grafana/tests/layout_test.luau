--!strict
-- Where cards go, what dragging an edge does, and how rows fit the screen.

local testing = require("../../.tools/testing.luau")

local layout = require("../lib/layout.luau")

local check = testing.check

local function card(id: string, extra: { [string]: any }?): any
  local result: any = { id = id }

  for name, value in extra or {} do
    result[name] = value
  end

  return result
end

local function options(extra: { [string]: any }?): layout.Options
  local result: any = { columns = 2, isWide = false, rowHeight = 184, fillsRows = true }

  for name, value in extra or {} do
    result[name] = value
  end

  return result
end

local function shape(rows: { layout.Row }): { { number } }
  local units: { { number } } = {}

  for r, row in rows do
    units[r] = {}

    for i, placed in row.cards do
      units[r][i] = placed.units
    end
  end

  return units
end

-- ── Rows ────────────────────────────────────────────────────────────────────

local cards = { card("a"), card("b"), card("c", { span = 2 }), card("d") }
check("spans become twelfths", shape(layout.rows(cards, options())), { { 6, 6 }, { 12 }, { 6 } })
check("three columns", shape(layout.rows(cards, options({ columns = 3 }))), { { 4, 8 }, { 8, 4 } })

local holed = { card("a"), card("b"), card("c", { span = 3 }) }
check(
  "without filling, the hole stays",
  shape(layout.rows(holed, options({ columns = 3, fillsRows = false }))),
  { { 4, 4 }, { 12 } }
)
check("one column", shape(layout.rows({ card("a") }, options({ columns = 1 }))), { { 12 } })

local sized = { card("a", { size = { compact = 4 } }), card("b") }
check("a dragged width wins and stops the filling", shape(layout.rows(sized, options())), { { 4, 6 } })
check("each panel has its own widths", shape(layout.rows(sized, options({ isWide = true }))), { { 6, 6 } })

local tall = layout.rows({ card("a", { height = "sm" }), card("b", { height = "lg" }) }, options())
check("a row is as tall as its tallest card", tall[1].body, math.floor(184 * 1.63))
check("a dragged height wins", layout.body(card("a", { height = "lg", bodyHeight = 201 }), options()), 200)

-- ── Dragging the right edge ─────────────────────────────────────────────────

local pair = layout.rows({ card("a"), card("b") }, options())[1]
local wider = layout.resizeWidth(pair, 1, 8.2)
check("the next card gives up its room", wider.final, { a = 8, b = 4 })
check("and stays in the row", wider.isPushing, false)
check("narrower gives it back", layout.resizeWidth(pair, 1, 4).final, { a = 4, b = 8 })

local whole = layout.resizeWidth(pair, 1, 12)
check("the whole row pushes the next card", whole.isPushing, true)
check("what shows still fits", whole.shown, { a = 9, b = 3 })
check("what is saved is what was asked", whole.final, { a = 12, b = 6 })
check("never under the minimum", layout.resizeWidth(pair, 1, 0).final, { a = 3, b = 9 })
check("the last card stops at the edge", layout.resizeWidth(pair, 2, 20).final, { a = 6, b = 6 })

local three = layout.rows({ card("a"), card("b"), card("c") }, options({ columns = 3 }))[1]
check("cards further on do not move", layout.resizeWidth(three, 1, 5).final, { a = 5, b = 3, c = 4 })

-- ── Heights that fit ────────────────────────────────────────────────────────

local function sum(list: { number }): number
  local total = 0

  for _, value in list do
    total += value
  end

  return total
end

check("what fits is left alone", layout.fit({ 184, 184 }, 400), { 184, 184 })
check("rows shrink in proportion", layout.fit({ 240, 480 }, 360), { 120, 240 })

local uneven = layout.fit({ 120, 400, 400 }, 560)
check("a short row stops where it can still be read", uneven[1], layout.FIT_BODY)
check("and the others make up for it", sum(uneven) <= 560, true)
check("a row that is short on purpose stays", layout.fit({ 80, 400 }, 300)[1], 80)
check("too many rows scroll at their own height", layout.fit({ 184, 184, 184 }, 300), { 184, 184, 184 })
check("no rows", layout.fit({}, 100), {})

testing.finish()
