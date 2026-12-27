--!strict
-- Cards on a free grid: moving, changing places, resizing, and what a file can say.

local testing = require("../../.tools/testing.luau")

local bento = require("../bento.luau")

local check = testing.check

local function place(x: number, y: number, w: number, h: number): bento.Place
  return { x = x, y = y, w = w, h = h }
end

local function least(): bento.Least
  return { w = 3, h = 2 }
end

local pair: bento.Places = { a = place(0, 0, 6, 4), b = place(6, 0, 6, 4), c = place(0, 4, 12, 3) }

local swapped = bento.move(pair, "a", 6, 0)
check("a card over another of its size changes places", { swapped.a.x, swapped.b.x, swapped.c.y }, { 6, 0, 4 })
check("the places given stay as they were", pair.a.x, 0)

local below = bento.move(pair, "a", 0, 6)
check("the cards under a gap fall upwards", { below.b.y, below.a.y, below.c.y }, { 0, 7, 4 })
check("a card never leaves the columns", bento.move(pair, "b", 20, 0).b.x, 6)

local wider = bento.resize(pair, "a", 8, 4, least)
check("the neighbor gives up its width", { wider.a.w, wider.b.x, wider.b.w }, { 8, 8, 4 })

local pushed = bento.resize(pair, "a", 11, 4, least)
check("and goes down when too little is left", { pushed.a.w, pushed.b.w, pushed.b.y }, { 11, 6, 4 })

check("a taller card pushes what is below", bento.resize(pair, "a", 6, 6, least).c.y, 6)
check("no card gets smaller than its least", bento.resize(pair, "a", 1, 1, least).a, place(0, 0, 3, 2))

local added = bento.copy({ a = place(0, 0, 6, 4), b = place(6, 0, 3, 4) })
bento.add(added, "c", 3, 2)
check("a new card takes the first gap", added.c, place(9, 0, 3, 2))
bento.add(added, "d", 6, 4)
check("or goes below all", added.d, place(0, 4, 6, 4))

check("no places, nothing arranged", bento.normalize(nil), nil)
check("an empty list is nothing too", bento.normalize({}), nil)
check(
  "a wrong place is made to fit",
  bento.normalize({ a = { x = 11, y = -3, w = 40, h = "x" } }),
  { a = place(0, 0, 12, 4) }
)

local clashing = bento.normalize({ a = place(0, 0, 6, 4), b = place(3, 2, 6, 4) }) :: bento.Places
check("and cards that overlap are separated", { clashing.a.y, clashing.b.y }, { 0, 4 })

local line = bento.line({ "a", "b", "c", "d", "e" }, 2)
check("a line uses all the columns", { line.a.w, line.b.x, line.c.w, line.e.x + line.e.w }, { 3, 3, 2, 12 })
check("and a seventh card begins another", bento.line({ "a", "b", "c", "d", "e", "f", "g" }, 2).g, place(0, 2, 12, 2))

testing.finish()
