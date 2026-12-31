--!strict

local hosts = require("../lib/hosts.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function target(typed: string): string
  local name, port = hosts.target(typed)

  return `{name} {port}`
end

check("a name", target(" loja.example.com "), "loja.example.com nil")
check("a name with a port", target("loja.example.com:8443"), "loja.example.com 8443")
check("a link", target("https://maria:made-up@loja.example.com:8443/a?b=c@d"), "loja.example.com 8443")
check("an address", target("198.51.100.20"), "198.51.100.20 nil")
check("IPv6", target("2001:db8::20"), "2001:db8::20 nil")
check("IPv6 with a port", target("http://[2001:db8::20]:80/"), "2001:db8::20 80")
check("no option of a program", target("--compare"), "nil nil")
check("two words", target("a b"), "nil nil")
check("nothing", target(""), "nil nil")

local host = hosts.new("loja.example.com", nil)
hosts.merge(host, { address = "198.51.100.20" })
hosts.merge(host, { ping = { by = "icmp", ms = 20, lost = false } })
hosts.merge(host, { ping = { by = "icmp", ms = 90, lost = false } })
hosts.merge(host, { ping = { by = "icmp", lost = true } })
hosts.merge(host, { ping = { by = "icmp", ms = 24, lost = false } })
hosts.merge(host, "not a message")

check("the address", host.address, "198.51.100.20")
check("the usual time", hosts.median(host.pings), 24)
check("no time yet", hosts.median({}), nil)
check("a quarter was lost", hosts.loss(host), 25)
check("the curve", hosts.curve({ 10, 20 }), { 0.15, 0.85 })
check("a flat curve", hosts.curve({ 10, 10 }), { 0.15, 0.15 })

local certificate = { name = "", names = {}, issuer = "", ends = 1800000000, version = "", protocol = "", problem = "" }
check("days that are left", hosts.days(certificate, 1799000000000), 11)
check("days that it is over", hosts.days(certificate, 1800100000000), -2)

local answers = {
  { server = "1", addresses = { "a", "b" } },
  { server = "2", addresses = { "b", "c" } },
  { server = "3", addresses = { "d" } },
}
check("one address in common", hosts.agrees(answers, answers[2]), true)
check("another place", hosts.agrees(answers, answers[3]), false)

testing.finish()
