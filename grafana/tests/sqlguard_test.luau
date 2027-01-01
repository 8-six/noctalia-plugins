--!strict
-- What the plugin refuses to send to a database.

local testing = require("../../.tools/testing.luau")

local query = require("../lib/query.luau")
local sqlguard = require("../lib/sqlguard.luau")

local check = testing.check

local READS = {
  "SELECT 1",
  "  select day, count(*) from run where $__timeFilter(day) group by 1;",
  "WITH a AS (SELECT 1) SELECT * FROM a",
  "(SELECT 1) UNION (SELECT 2)",
  "SHOW TABLES",
  "EXPLAIN SELECT 1",
  "-- the last delete; of the day\nSELECT 1",
  "/* update; */ SELECT 1",
  "SELECT 'drop table x; delete' AS note",
  'SELECT "update", t.delete, `into` FROM t',
  "SELECT updated_at, deleted FROM t",
  "SELECT 'it''s; fine' FROM t ; \n",
  "SELECT a--b, c - -d FROM t -- delete",
  "SELECT 'a\\\\', `drop` FROM t",
}

for _, sql in READS do
  check(`reads: {sql}`, sqlguard.problem(sql), nil)
end

local WRITES = {
  "DELETE FROM run",
  "update run set ok = true",
  "",
  "CALL clean()",
  "WITH gone AS (DELETE FROM run RETURNING *) SELECT * FROM gone",
  "EXPLAIN ANALYZE DELETE FROM run",
  "SELECT * INTO copy FROM run",
  "SELECT * FROM run FOR UPDATE",
  "/*! DELETE FROM run */",
  "SELECT 1 /*! INTO OUTFILE 'x' */",
  "SELECT 1 /* a */ INTO b",
  "SELECT updated, 1 FROM t FOR\tUpdate",
  "SELECT 'open', t.delete, delete",
}

for _, sql in WRITES do
  check(`writes: {sql}`, sqlguard.problem(sql), "sql_write")
end

check("two statements", sqlguard.problem("SELECT 1; SELECT 2"), "sql_several")
check("a write after a read", sqlguard.problem("SELECT 1; DROP TABLE run"), "sql_several")
-- For MySQL the backslash keeps the text open, and for Postgres it ends there.
check("hidden behind a backslash", sqlguard.problem("SELECT '\\'; DROP TABLE run; --'"), "sql_several")
check("hidden behind a minus of MySQL", sqlguard.problem("SELECT 1--1; DROP TABLE run"), "sql_several")

local typed = query.targetFromText("rate(http_requests_total[5m])")
check("another language is not SQL", sqlguard.problemOf(typed, "prometheus"), nil)
check("the same text for a database", sqlguard.problemOf(typed, "grafana-postgresql-datasource"), "sql_write")
check("a query with SQL of its own", sqlguard.problemOf({ rawSql = "DROP TABLE run" }, "unknown"), "sql_write")
check("a query without SQL", sqlguard.problemOf({ expr = "up" }, "prometheus"), nil)

local source = { uid = "pg", type = "postgres" }
local effective: any = { spec = { targets = { { rawSql = "DROP TABLE run" } }, datasource = source }, vars = {} }
local known: any = { byName = {}, byUid = { pg = source }, list = {} }
local body, failure = query.build(effective, known, 0, 3600000, 330)
check("a card does not send it", { body == nil, failure }, { true, { kind = "sql_write" } } :: { any })

testing.finish()
