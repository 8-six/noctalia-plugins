--!strict
-- Variables in a query, in each format Grafana has.

local testing = require("../../.tools/testing.luau")

local interpolate = require("../lib/interpolate.luau")
local types = require("../lib/types.luau")

local check = testing.check

local vars: types.VarMap = {
  dist = { name = "dist", values = { "$__all" }, options = { "North", "South" }, includeAll = true, multi = true },
  ent = { name = "ent", values = { "$__all" }, allValue = ".*", includeAll = true },
  one = { name = "one", values = { "x.y" } },
  many = { name = "many", values = { "a", "b'c" }, multi = true },
}
local ctx: interpolate.Context =
  { vars = vars, dsType = "prometheus", builtins = interpolate.builtins(0, 3600000, 60000, "1m") }
check("regex all", interpolate.text('up{d=~"$dist"}', ctx), 'up{d=~"(North|South)"}')
check("allValue", interpolate.text('up{e=~"${ent}"}', ctx), 'up{e=~".*"}')
check("single", interpolate.text("$one", ctx), "x.y")
check("braces fmt", interpolate.text("${many:csv}", ctx), "a,b'c")
check("brackets", interpolate.text("[[one]]", ctx), "x.y")
check("interval", interpolate.text("rate(x[$__interval])", ctx), "rate(x[1m])")
check(
  "macro kept",
  interpolate.text("WHERE $__timeFilter(t) AND $__interval_ms", ctx),
  "WHERE $__timeFilter(t) AND 60000"
)
check("unknown kept", interpolate.text("$nope", ctx), "$nope")
check("side by side", interpolate.text("$one[[one]]${one}$ [[ $one", ctx), "x.yx.yx.y$ [[ x.y")
check("macro with variable", interpolate.text("$__timeGroup($one, $__interval)", ctx), "$__timeGroup(x.y, 1m)")
local sctx: interpolate.Context = { vars = vars, dsType = "grafana-postgresql-datasource", builtins = {} }
check("sql multi", interpolate.text("IN ($many)", sctx), "IN ('a','b''c')")
check("sql all", interpolate.text("IN ($dist)", sctx), "IN ('North','South')")
local gctx: interpolate.Context = { vars = vars, dsType = "testdata", builtins = {} }
check("glob", interpolate.text("$many", gctx), "{a,b'c}")
check(
  "deep",
  interpolate.deep({ refId = "$one", expr = "$one", datasource = { uid = "$one" } }, ctx),
  { datasource = { uid = "$one" }, expr = "x.y", refId = "$one" }
)
check("json", interpolate.text("${many:json}", ctx), '["a","b\'c"]')
check("lucene", interpolate.text("${many:lucene}", ctx), '("a" OR "b\'c")')

testing.finish()
