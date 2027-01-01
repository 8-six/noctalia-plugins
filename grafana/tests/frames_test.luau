--!strict
-- Data frames to series and tables, and the math on them.

local testing = require("../../.tools/testing.luau")

local frames = require("../lib/frames.luau")

local check = testing.check

local response: any = {
  results = {
    A = {
      status = 200,
      frames = {
        {
          schema = {
            refId = "A",
            fields = {
              { name = "time", type = "time" },
              { name = "Value", type = "number", labels = { instance = "a" } },
            },
          },
          data = { values = { { 1000, 2000, 3000 }, { 1, 2, 3 } } },
        },
        {
          schema = {
            refId = "A",
            fields = {
              { name = "time", type = "time" },
              {
                name = "Value",
                type = "number",
                labels = { instance = "b" },
                config = { displayNameFromDS = "B!" },
              },
            },
          },
          data = { values = { { 1000, 2000, 3000 }, { 5, nil :: any, 7 } } },
        },
      },
    },
    T = {
      frames = {
        {
          schema = { fields = { { name = "region", type = "string" }, { name = "events", type = "number" } } },
          data = { values = { { "North", "South" }, { 42, 17 } } },
        },
      },
    },
    E = { error = "boom", status = 500 },
  },
}
local parsed = frames.parse(response)
check("series n", #parsed.series, 2)
check("series name labels", parsed.series[1].name, "a")
check("series name ds", parsed.series[2].name, "B!")
check("tables", #parsed.tables, 3)
check("table row", parsed.tables[3]().rows[2], { "South", "17" })
check("errors", parsed.errors, { "E: boom" })
check("reduce last", frames.reduce({ 1, 2, nil }, 3, "lastNotNull"), 2)
check("reduce mean", frames.reduce({ 1, 2, 3 }, 3, "mean"), 2)
check("reduce max", frames.reduce({ 1, 5, 3 }, 3, "max"), 5)
check("reduce delta", frames.reduce({ 1, 5, 3, 4 }, 4, "delta"), 5)
check("reduce median", frames.reduce({ 4, 1, 3, 2 }, 4, "median"), 2.5)
check("reduce count empty", frames.reduce({}, 0, "count"), 0)
check("reduce empty", frames.reduce({}, 0, "mean"), nil)
-- The length of a list with holes can stop at any of them.
local holey = table.create(8) :: { number? }
holey[1], holey[6], holey[7] = 10, 60, 70
check("the last value after a hole and before one", frames.reduce(holey, 8, "lastNotNull"), 70)
check("all the values around holes", frames.reduce(holey, 8, "mean"), 140 / 3)
check("the median around holes", frames.reduce(holey, 8, "median"), 60)
check("the last sample is a hole", frames.reduce(holey, 8, "last"), nil)

local function series(times: { number }, values: { number? }): frames.Series
  return { name = "s", refId = "A", times = times, values = values }
end

check("resample averages", frames.resample(series({ 0, 10, 20, 30 }, { 1, 3, 5, 7 }), 0, 40, 2), {
  { at = 0, values = { 2, 6 } },
})
check("resample joins sparse samples", frames.resample(series({ 0, 20, 40 }, { 1, 3, 5 }), 0, 50, 5), {
  { at = 0, values = { 1, 2, 3, 4, 5 } },
})
local holed = frames.resample(series({ 0, 10, 20, 70, 80, 90 }, { 1, 1, 1, 2, 2, 2 }), 0, 100, 10)
check("resample keeps real holes", holed, { { at = 0, values = { 1, 1, 1 } }, { at = 7, values = { 2, 2, 2 } } })
check("valueAt", frames.valueAt(holed, 8), 2)
check("valueAt in hole", frames.valueAt(holed, 4), nil)
check("resample drops outside", #frames.resample(series({ -5, 500 }, { 1, 1 }), 0, 100, 10), 0)

-- More samples than columns: the distance between columns is not a hole.
local dense: any = { name = "dense", refId = "A", times = {}, values = {} }

for i = 1, 3000 do
  dense.times[i], dense.values[i] = i * 1000, i
end

check("dense data is one line", #frames.resample(dense, 0, 3000000, 100), 1)

for i = 1200, 1500 do
  dense.values[i] = nil
end

check("but for a real hole", #frames.resample(dense, 0, 3000000, 100), 2)

local uneven: any = { name = "uneven", refId = "A", times = {}, values = {} }

for i = 1, 100 do
  uneven.times[i], uneven.values[i] = i * 10000 + i // 6 * 40000, i
end

check("many holes", #frames.resample(uneven, 0, 1700000, 240) > 8, true)
check("no more lines than asked", #frames.resample(uneven, 0, 1700000, 240, 4) <= 4, true)
check("the nth value", frames.nth({ 5, 1, 4, 1, 3 }, 3), 3)
check("the last one", frames.nth({ 5, 1, 4, 1, 3 }, 5), 5)

testing.finish()
