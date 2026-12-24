--!strict
-- Query variables without options: which to ask for, how, and what goes into the query.

local testing = require("../../.tools/testing.luau")

local card = require("../lib/card.luau")
local dashboard = require("../lib/dashboard.luau")
local interpolate = require("../lib/interpolate.luau")
local query = require("../lib/query.luau")
local sync = require("../lib/sync.luau")
local types = require("../lib/types.luau")
local varresolve = require("../lib/varresolve.luau")

local check = testing.check

-- As Grafana saves it: variables that refresh on open keep no options, and All stays as $__all.
local pgDash: any = {
  templating = {
    list = {
      {
        name = "region",
        type = "query",
        datasource = { type = "grafana-postgresql-datasource", uid = "pg1" },
        query = "SELECT id FROM region",
        refresh = 1,
        includeAll = true,
        multi = true,
        current = { text = "All", value = { "$__all" } },
        options = {},
      },
      {
        name = "site",
        type = "query",
        datasource = { type = "grafana-postgresql-datasource", uid = "pg1" },
        definition = "SELECT id FROM site WHERE region_id IN ($region)",
        query = {
          rawSql = "SELECT id FROM site WHERE region_id IN ($region)",
          refId = "PostgresVariableQueryEditor",
        },
        refresh = 1,
        includeAll = true,
        multi = true,
        current = { text = "All", value = "$__all" },
        options = {},
      },
      { name = "limit", type = "custom", query = "10,20", current = { text = "20", value = "20" } },
      { name = "search", type = "textbox", query = "", current = { value = "" } },
      {
        name = "unset",
        type = "query",
        datasource = { type = "grafana-postgresql-datasource", uid = "pg1" },
        query = "SELECT id FROM x",
        refresh = 1,
        current = {},
        options = {},
      },
    },
  },
  panels = {
    {
      id = 49,
      type = "stat",
      title = "Daily success rate",
      datasource = { type = "grafana-postgresql-datasource", uid = "pg1" },
      targets = {
        {
          refId = "A",
          format = "table",
          rawSql = "SELECT 100.0 * avg(ok::int) FROM run WHERE site_id IN ($site) AND $__timeFilter(day) LIMIT $limit",
        },
      },
    },
  },
}
local pgDs: any =
  { byName = {}, byUid = { pg1 = { uid = "pg1", type = "grafana-postgresql-datasource", name = "PG" } }, list = {} }
local pgUp = sync.upstream(pgDash, pgDash.panels[1], { region = { "$__all" }, site = { "$__all" } })
check("pg used vars", #pgUp.vars, 2) -- site and limit
local pgCard: any = { id = "c-pg", source = { kind = "import", uid = "MHu5KQ6Gk", upstream = pgUp } }
local pgEff = card.effective(pgCard)
check("pg needs options", varresolve.needsOptions(pgEff.vars.site), true)
check("custom has options", varresolve.needsOptions(pgEff.vars.limit), false)
-- Without options, All becomes '' and Postgres says: invalid input syntax for type integer.
local bugCtx: any = { vars = pgEff.vars, dsType = "grafana-postgresql-datasource", builtins = {} }
check("bug reproduced", interpolate.text("IN ($site)", bugCtx), "IN ('')")
-- So the query must not leave with an empty variable.
local body0, failure = query.build(pgEff, pgDs, 0, 3600000, 330)
check("pg blocked", body0, nil)
check("pg blocked failure", failure, { kind = "var_unresolved", var = "site" })
-- `site` depends on `region`.
local defs = varresolve.definitions(pgDash)
check("plan deps", varresolve.plan({ "site" }, defs), { "region", "site" })
check("query text table", varresolve.queryText(defs.site), "SELECT id FROM site WHERE region_id IN ($region)")
check("kind pg", varresolve.kind("grafana-postgresql-datasource"), "sql")
check("kind loki", varresolve.kind("loki"), nil)
-- The answer for the variable holds integers.
local regionResponse = {
  results = {
    tempvar = {
      frames = {
        { schema = { fields = { { name = "id", type = "number" } } }, data = { values = { { 1, 2, 2 } } } },
      },
    },
  },
}
local all: types.VarMap = {}

for _, v in dashboard.variables(pgDash, nil) do
  all[v.name] = v
end

varresolve.apply(all.region, varresolve.options("sql", regionResponse))
check("dist options", all.region.options, { "1", "2" })
local req: any = varresolve.request(
  "sql",
  interpolate.text(
    varresolve.queryText(defs.site) or "",
    { vars = all, dsType = "grafana-postgresql-datasource", builtins = {} }
  ),
  { uid = "pg1", type = "grafana-postgresql-datasource" },
  0,
  3600000
)
check("var request path", req.path, "/api/ds/query")
check("var request sql", req.body.queries[1].rawSql, "SELECT id FROM site WHERE region_id IN ('1','2')")
check("var request refId", req.body.queries[1].refId, "tempvar")
check("var request format", req.body.queries[1].format, "table")
local siteResponse = {
  results = {
    tempvar = {
      frames = {
        {
          schema = { fields = { { name = "__text" }, { name = "__value" } } },
          data = { values = { { "Ent 7", "Ent 9" }, { 7, 9 } } },
        },
      },
    },
  },
}
varresolve.apply(pgEff.vars.site, varresolve.options("sql", siteResponse))
check("__value column", pgEff.vars.site.options, { "7", "9" })
local body1: any = query.build(pgEff, pgDs, 0, 3600000, 330)
check(
  "pg query sent",
  body1.queries[1].rawSql,
  "SELECT 100.0 * avg(ok::int) FROM run WHERE site_id IN ('7','9') AND $__timeFilter(day) LIMIT 20"
)
check("pg datasource", body1.queries[1].datasource.uid, "pg1")
-- A single value chosen on the card goes raw, as in Grafana.
pgCard.vars = { site = { "7" } }
local pgEff2 = card.effective(pgCard)
check("chosen skips fetch", varresolve.needsOptions(pgEff2.vars.site), false)
local single: any = {
  vars = { id = { name = "id", type = "query", values = { "5" }, options = {} } },
  dsType = "postgres",
  builtins = {},
}
check("int single raw", interpolate.text("WHERE id = $id", single), "WHERE id = 5")
-- All with allValue needs no fetch.
local withAll: any =
  { name = "e", type = "query", values = { "$__all" }, options = {}, allValue = "-1", includeAll = true }
check("allValue no fetch", varresolve.needsOptions(withAll), false)
check(
  "allValue raw",
  interpolate.text("e = $e", { vars = { e = withAll }, dsType = "postgres", builtins = {} }),
  "e = -1"
)
-- No saved value: the first option, or All when the variable has it.
local sv: any = { name = "unset", type = "query", values = {}, options = {} }
check("no current needs", varresolve.needsOptions(sv), true)
varresolve.apply(sv, { "3", "4" })
check("no current first", sv.values, { "3" })
local sv2: any = { name = "x", type = "query", values = {}, options = {}, includeAll = true }
varresolve.apply(sv2, { "3" })
check("no current all", sv2.values, { "$__all" })
-- A variable query without rows stays empty, so the card can say so.
local empty: any = { name = "z", type = "query", values = { "$__all" }, options = {}, includeAll = true }
varresolve.apply(empty, varresolve.options("sql", { results = { tempvar = { frames = {} } } }))
check("no rows still empty", varresolve.emptyVar({ z = empty }), "z")
check(
  "textbox empty ok",
  varresolve.emptyVar({ b = { name = "b", type = "textbox", values = { "" }, options = {} } }),
  nil
)
check(
  "resp error",
  varresolve.responseError({ results = { tempvar = { error = "relation x does not exist" } } }),
  "relation x does not exist"
)
-- Prometheus label_values.
local preq: any =
  varresolve.request("prometheus", 'label_values(up{job="api"}, instance)', { uid = "prom" }, 0, 3600000)
check(
  "prom path",
  preq.path,
  "/api/datasources/uid/prom/resources/api/v1/label/instance/values?"
    .. "start=0&end=3600&match%5B%5D=up%7Bjob%3D%22api%22%7D"
)
check(
  "prom options",
  varresolve.options("prometheus", { status = "success", data = { "a:1", "b:2" } }),
  { "a:1", "b:2" }
)
local _, perr = varresolve.request("prometheus", "query_result(up)", { uid = "prom" }, 0, 1)
check("prom unsupported", perr, "unsupported_query")

local chain = varresolve.definitions({
  templating = {
    list = {
      { name = "x", type = "query" },
      { name = "y", type = "query" },
      { name = "z", type = "query" },
      { name = "other", type = "query" },
      { name = "wanted", type = "query", query = "a $x ${y:csv} [[z]] $__interval $__timeFilter(t)" },
    },
  },
})
check(
  "plans every variable a query mentions, in order",
  varresolve.plan({ "wanted" }, chain),
  { "x", "y", "z", "wanted" }
)

testing.finish()
