--!strict

local browsers = require("../lib/browsers.luau")
local curl = require("../lib/curl.luau")
local proxies = require("../lib/proxies.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function address(line: string): string?
  local proxy = proxies.read(line)

  return if proxy then `{proxy.name}|{proxy.address}` else nil
end

check("a host and a port", address(" 198.51.100.7:8080 "), "|198.51.100.7:8080")
check("as sellers write it", address("gate.example.com:8080:maria:made-up"), "|maria:made-up@gate.example.com:8080")
check("with a scheme too", address("socks5://192.0.2.41:1080:a:b"), "|socks5://a:b@192.0.2.41:1080")
check("a login before the host", address("maria:made-up@198.51.100.7:8080"), "|maria:made-up@198.51.100.7:8080")
check("with a name", address("br-1, http://198.51.100.7:8080"), "br-1|http://198.51.100.7:8080")
check("not an address", address("198.51.100.7"), nil)

local list: { proxies.Proxy } = {}
local added, wrong =
  proxies.paste(list, "br-1 198.51.100.7:8080\r\n\r\n198.51.100.8:8080\n198.51.100.7:8080\nnothing\n")
check("the new ones", added, 2)
check("the lines without one", wrong, 1)
check("one without a name gets its address", list[2].name, "198.51.100.8:8080")
check("the ids", { list[1].id, list[2].id }, { "1", "2" })

local id = proxies.save(list, { id = "1", name = " br ", address = "198.51.100.7:8080:maria:made-up" })
check("it keeps its id", id, "1")
check("a changed one", list[1], { id = "1", name = "br", address = "maria:made-up@198.51.100.7:8080" })
check("no name", proxies.mistake({ id = "", name = " ", address = "198.51.100.7:1" }), "name")
check("no port", proxies.mistake({ id = "", name = "a", address = "198.51.100.7" }), "address")
check("a file that somebody broke", proxies.list({ 1, { id = "../x", name = "a", address = "a:1" } }), {})

local function result(line: string, body: string): proxies.Result
  local _, own = proxies.result(line, body)

  return own
end

check(
  "one that answers",
  result("3 200 0 0.0841 0 ", "198.51.100.7\n"),
  { isTrying = false, ms = 84, exit = "198.51.100.7" }
)
check(
  "a wrong password",
  result("3 000 407 0.1 56 CONNECT tunnel failed", ""),
  { isTrying = false, problem = "password" }
)
check("nobody there", result("3 000 000 0 7 Failed to connect", "").problem, "refused")
check("too slow", result("3 000 000 15 28 Timed out", "").problem, "timeout")
check("the words of curl", result("3 000 000 0 97 Not a SOCKS proxy", "").line, "Not a SOCKS proxy")
check("another status", result("3 503 0 0.2 0 ", "").line, "HTTP 503")
check("a line of something else", (proxies.result("curl: (2) no", "")), nil)

local config = curl.proxiesConfig({
  { id = "1", name = "a", address = "http://maria:made%40up@198.51.100.7:8080" },
  { id = "2", name = "b", address = "a:b%40@198.51.100.8:1" },
}, "https://example.com", "/p/exit-")
check("the encoding of a link is undone", string.find(config, 'proxy-user = "maria:made@up"', 1, true) ~= nil, true)
check("without a scheme it is as it is", string.find(config, 'proxy-user = "a:b%40"', 1, true) ~= nil, true)
check("each has its own file", string.find(config, 'output = "/p/exit-2"', 1, true) ~= nil, true)

local arguments = browsers.arguments("chromium", {
  folder = "/p",
  proxy = "http://maria:made-up@198.51.100.7:8080",
  language = "",
  flags = "",
  isContinued = false,
})
check("a password is no argument", table.find(arguments, "--proxy-server=198.51.100.7:8080") ~= nil, true)

testing.finish()
