--!strict

local computers = require("../lib/computer.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local decoded = {
  A = {
    { ifname = "lo", addr_info = { { family = "inet", ["local"] = "127.0.0.1" } } },
    { ifname = "tailscale0", addr_info = { { family = "inet", ["local"] = "100.64.0.7" } } },
    {
      ifname = "zeth0",
      addr_info = { { family = "inet", ["local"] = "192.0.2.14" }, { family = "inet6", ["local"] = "fe80::1" } },
    },
  },
  R = { { dev = "zeth0", gateway = "192.0.2.1" } },
}

noctalia.json.decode = function(text: string)
  return (decoded :: any)[text]
end

local found = computers.read(
  table.concat({
    'listen tcp   LISTEN 0      511        127.0.0.1:3000       0.0.0.0:*    users:(("node",pid=11,fd=20))',
    'listen tcp   LISTEN 0      511            [::1]:3000          [::]:*    users:(("node",pid=11,fd=21))',
    'listen tcp   LISTEN 0      5            0.0.0.0:8080       0.0.0.0:*    users:(("python3",pid=12,fd=3))',
    'listen tcp   LISTEN 0      5                  *:6800             *:*    users:(("scrapyd",pid=13,fd=3))',
    "listen tcp   LISTEN 0      4096       127.0.0.1:631        0.0.0.0:*",
    "listen udp   UNCONN 0      0      127.0.0.53%lo:53         0.0.0.0:*",
    'open 0      0        192.0.2.14:4001  198.51.100.20:443  users:(("firefox",pid=20,fd=9))',
    'open 0      0        192.0.2.14:4002  198.51.100.20:443  users:(("firefox",pid=20,fd=10))',
    'open 0      0        192.0.2.14:4003  198.51.100.21:443  users:(("firefox",pid=20,fd=11))',
    'open 0      0        [::ffff:192.0.2.14]:4004  [::ffff:192.0.2.41]:1080  users:(("python3",pid=12,fd=5))',
    'open 0      0        127.0.0.1:4005  127.0.0.1:3000  users:(("python3",pid=12,fd=6))',
    "addresses A",
    "route R",
    "speed zeth0 1000",
    "server 192.0.2.53",
    "server 192.0.2.53",
    "program 11 /home/maria/loja-web\tnode --token=made-up server.js",
    "program 12 /home/maria\tpython3 -m http.server 8080",
    "program 13 /home/maria\t/opt/scrapyd --config x",
  }, "\n"),
  "/home/maria"
)

local function port(position: number): string
  local own = found.ports[position]
  local reach = if own.isReachable then "open" else "local"

  return `{own.protocol} {own.number} {own.program} {own.pid} {reach} {own.detail}`
end

check("both versions of IP are one port", #found.ports, 5)
check("a port of another user", port(1), "tcp 631   local ")
check("the folder tells the project", port(2), "tcp 3000 node 11 local loja-web")
check("the home folder tells nothing", port(3), "tcp 6800 scrapyd 13 open ")
check("a module of Python", port(4), "tcp 8080 python3 12 open http.server")
check("udp comes last", port(5), "udp 53   local ")

local script = computers.read(
  'listen tcp LISTEN 0 5 *:1 *:* users:(("node",pid=1,fd=3))\n'
    .. 'listen tcp LISTEN 0 5 *:2 *:* users:(("node",pid=2,fd=3))\n'
    .. "program 1 /home/maria\tnode /srv/shop/server.js\nprogram 2 /home/maria\tnode --token=made-up x.js",
  "/home/maria"
)
check("a script", script.ports[1].detail, "server.js")
check("no option, which could be a secret", script.ports[2].detail, "")

check("without what stays here", found.count, 4)
check("who talks the most", found.talkers[1].program, "firefox")
check("with whom", found.talkers[1].remotes, {
  { address = "198.51.100.20:443", count = 2 },
  { address = "198.51.100.21:443", count = 1 },
})
check("the main way first", found.interfaces, {
  { name = "zeth0", address = "192.0.2.14", speed = 1000, isMain = true },
  { name = "tailscale0", address = "100.64.0.7", isMain = false } :: any,
})
check("the gateway", found.gateway, "192.0.2.1")
check("each server once", found.servers, { "192.0.2.53" })
check("nothing at all", computers.read("", "/").ports, {})

testing.finish()
