--!strict
-- The plugin only reads: nothing but a query leaves with a body.

local testing = require("../../.tools/testing.luau")

local client = require("../service/client.luau")
local turns = require("../shared/turns.luau")

local check = testing.check

local sent: { HttpRequest } = {}
local host: any = noctalia

host.http = function(request: HttpRequest): boolean
  table.insert(sent, request)
  return true
end

local connection: any = { id = "g-test", name = "Test", url = "http://127.0.0.1:3000", auth = "token" }

-- What leaves for these options, as "METHOD url", or the error.
local function ask(options: any): string
  local answer = "waiting"
  table.clear(sent)

  client.request(client.new(turns.new(1000)), connection, "secret", options, function(response)
    answer = response.error or "ok"
  end)

  return if sent[1] then `{sent[1].method} {sent[1].url}` else answer
end

check("reading", ask({ path = "/api/health" }), "GET http://127.0.0.1:3000/api/health")
check("a query", ask({ path = "/api/ds/query", body = {} }), "POST http://127.0.0.1:3000/api/ds/query")
check(
  "a method is not a choice",
  ask({ path = "/api/health", method = "DELETE" }),
  "GET http://127.0.0.1:3000/api/health"
)

for _, path in
  {
    "/api/dashboards/db",
    "/api/annotations",
    "/api/alertmanager/grafana/api/v2/silences",
    "/api/ds/query/../../dashboards/db",
    "/api/ds/query?x=1",
  }
do
  check(`a body for {path}`, ask({ path = path, body = {} }), "refused")
end

testing.finish()
