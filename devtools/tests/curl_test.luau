--!strict

local curl = require("../lib/curl.luau")
local pretty = require("../lib/pretty.luau")
local requests = require("../lib/requests.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check
local FILES: curl.Files = { headers = "/p/h", body = "/p/b", sent = "/p/s" }

local function has(text: string, line: string): boolean
  return string.find(`\n{text}`, `\n{line}\n`, 1, true) ~= nil
end

local request = requests.new()
request.method, request.url, request.headers = "POST", 'https://example.com/"a"', "x-empty:\nx-path: a\\b"
request.body, request.target, request.proxy = "a=1", "chrome146", "http://user:made-up@203.0.113.7:8080"

local config = curl.config(request, FILES, "sid=1")
check("a quote in an address is escaped", has(config, [[url = "https://example.com/\"a\""]]), true)
check("a backslash in a header is escaped", has(config, [[header = "x-path: a\\b"]]), true)
check("an empty header is sent empty", has(config, [[header = "x-empty;"]]), true)
check("the body comes from a file", has(config, [[data-binary = "@/p/s"]]), true)
check("the cookies of the session go along", has(config, [[header = "cookie: sid=1"]]), true)
check("only web addresses are allowed", has(config, [[proto = "=http,https"]]), true)
check("it looks like the browser", has(config, [[impersonate = "chrome146"]]), true)

local answer = curl.answer({
  http_code = 200,
  http_version = "2",
  time_namelookup = 0.012,
  time_connect = 0.033,
  time_appconnect = 0.067,
  time_starttransfer = 0.165,
  time_total = 0.184,
  size_download = 18400,
}, 5)
check("the phases add up", answer.phases, { dns = 12, tcp = 21, tls = 34, wait = 98, receive = 19 })
check(
  "without TLS there is no phase of it",
  curl.answer({ time_connect = 0.01, time_starttransfer = 0.03 }, 5).phases.tls,
  0
)

local measure = curl.measure("200 0.100\n200 0.300\n429 0.010\n000 0.000\n", 5, 2)
check("half of the requests were faster than p50", measure.p50, 100)
check("p95 is the slowest of a few", measure.p95, 300)
check("the first 429 has its place", measure.limitedAt, 3)
check("what failed or never ended counts", measure.failed, 3)

local function shown(text: string): { string }
  local list: { string } = {}

  for i, line in (pretty.lines(text)) do
    list[i] = string.rep(" ", line.indent) .. (if line.name then `{line.name}: ` else "") .. line.text
  end

  return list
end

check("JSON gets lines", shown([[{"a":[1,"x, y"],"b":{},"c":null}]]), {
  "{",
  ' "a": [',
  "  1,",
  '  "x, y"',
  " ],",
  ' "b": {},',
  ' "c": null',
  "}",
})
check("a quote inside a text does not end it", shown([[["a\"b"]\]]), shown([[["a\"b"]\]]))
check("what only looks like JSON stays as it is", shown("{% if a %}\nb"), { "{% if a %}", "b" })
check("text keeps its lines", shown("a\n\nb\n"), { "a", "", "b" })

local _, isCut = pretty.lines(string.rep("a\n", 1000))
check("a long body is cut, and says so", isCut, true)

local sample = curl.sample("403 512 text/html; charset=utf-8|")
check("a sample has the status", sample.status, 403)
check("a sample has the size", sample.size, 512)
check("a sample has the type without the rest", sample.kind, "text/html")
check("a sample may have no type", curl.sample("204 0 |").kind, "")

testing.finish()
