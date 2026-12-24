--!strict
-- From a Grafana panel and its answer to what the card draws.

local testing = require("../../.tools/testing.luau")

local card = require("../lib/card.luau")
local dashboard = require("../lib/dashboard.luau")
local frames = require("../lib/frames.luau")
local model = require("../lib/model.luau")
local tables = require("../lib/tables.luau")
local types = require("../lib/types.luau")

local check = testing.check

type Column = { name: string, type: string, values: { any } }

local function build(panel: any, columns: { Column }): types.Model
  local fields, values = {}, {}

  for i, column in columns do
    fields[i] = { name = column.name, type = column.type }
    values[i] = column.values
  end

  local frame = { schema = { fields = fields }, data = { values = values } }
  local answer = frames.parse({ results = { A = { status = 200, frames = { frame } } } })
  panel.id, panel.title = 1, "Test"
  local effective: card.Effective = {
    spec = dashboard.normalize(panel),
    vars = {},
    from = "now-1h",
    to = "now",
    refreshSeconds = 60,
    colors = "theme",
    title = "Test",
  }

  return model.build(effective, answer, 0, 100, { buckets = 10, separator = "" })
end

local function column(name: string, kind: string, values: { any }): Column
  return { name = name, type = kind, values = values }
end

local LONG = {
  column("day", "string", { "01/12", "01/12", "02/12" }),
  column("status", "string", { "ok", "failed", "ok" }),
  column("amount", "number", { 5, 1, 7 }),
}

-- ── Columns ─────────────────────────────────────────────────────────────────

local matrix = build({
  type = "barchart",
  options = { stacking = "normal" },
  fieldConfig = {
    overrides = {
      {
        matcher = { id = "byName", options = "failed" },
        properties = { { id = "color", value = { mode = "fixed", fixedColor = "red" } } },
      },
    },
  },
  transformations = {
    {
      id = "groupingToMatrix",
      options = { rowField = "day", columnField = "status", valueField = "amount" },
    },
  },
}, LONG)
local grouped = matrix.columns :: types.ColumnsModel
check("matrix: kind", matrix.kind, "barchart")
check("matrix: one category per day", grouped.names, { "01/12", "02/12" })
check("matrix: one group per status", { grouped.groups[1].name, grouped.groups[2].name }, { "ok", "failed" })
check("matrix: values", grouped.groups[1].values, { 5, 7 })
check("matrix: color from the override", grouped.groups[2].color, "red")
check("matrix: stacked", grouped.isStacked, true)
check("matrix: the scale holds the stack", (matrix.yMax or 0) >= 7, true)
check("matrix: nothing left undone", matrix.notices, {})

local timeless = build({ type = "timeseries" }, {
  column("month", "string", { "Nov", "Dec" }),
  column("total", "number", { 3, 4 }),
})
check("a time chart without times becomes columns", timeless.kind, "barchart")

local unknown = build({ type = "table", transformations = { { id = "joinByField" } } }, LONG)
check("an unknown transformation is reported", unknown.notices, { "transformations" })

-- ── Items ───────────────────────────────────────────────────────────────────

local pie = build({ type = "piechart" }, {
  column("Success", "number", { 90 }),
  column("Failure", "number", { 10 }),
})
local slices = pie.items :: { types.ItemModel }
check("pie: one slice per column", { slices[1].name, slices[2].name }, { "Success", "Failure" })
check("pie: values", { slices[1].value, slices[2].value }, { 90, 10 })

local gauge = build({ type = "gauge", fieldConfig = { defaults = { unit = "percent" } } }, {
  column("Rate", "number", { 98.2 }),
})
local reading = (gauge.items :: { types.ItemModel })[1]
check("gauge: a percentage goes to 100", { reading.lo, reading.hi }, { 0, 100 })

-- ── Tables ──────────────────────────────────────────────────────────────────

local colored = build({
  type = "table",
  fieldConfig = {
    defaults = {
      custom = { cellOptions = { type = "color-text" } },
      thresholds = { steps = { { color = "red" }, { color = "green", value = 90 } } },
    },
    overrides = {
      { matcher = { id = "byName", options = "rate" }, properties = { { id = "unit", value = "percent" } } },
    },
  },
}, {
  column("name", "string", { "North", "South" }),
  column("rate", "number", { 98, 61 }),
})
local drawn = colored.table :: types.TableModel
check("table: columns", drawn.columns, { "name", "rate" })
check("table: unit of one column", { drawn.rows[1][2], drawn.rows[2][2] }, { "98%", "61%" })
check("table: threshold colors", {
  if drawn.colors then drawn.colors[1][2] else "",
  if drawn.colors then drawn.colors[2][2] else "",
}, { "green", "red" })

local sortable = build({ type = "table", fieldConfig = { defaults = { unit = "bytes" } } }, {
  column("host", "string", { "b", "a", "c" }),
  column("used", "number", { 900, 2048, 5 }),
})
local sortedTable = sortable.table :: types.TableModel
check("table: as it came", tables.order(sortedTable, nil), { 1, 2, 3 })
check(
  "table: numbers sort by value and not by their text",
  tables.order(sortedTable, { column = 2, isDescending = true }),
  { 2, 1, 3 }
)
check("table: names sort too", tables.order(sortedTable, { column = 1, isDescending = false }), { 2, 1, 3 })

-- ── Empty ───────────────────────────────────────────────────────────────────

check("no rows is no data", model.hasData(build({ type = "stat" }, { column("n", "number", {}) })), false)

testing.finish()
