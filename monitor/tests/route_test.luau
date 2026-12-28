--!strict

local testing = require("../../.tools/testing.luau")

local route = require("../lib/route.luau")

local check = testing.check

local ROUTE = [[
Iface	Destination	Gateway 	Flags	RefCnt	Use	Metric	Mask		MTU	Window	IRTT
wlan0	00000000	010200C0	0003	0	0	600	00000000	0	0	0
eth0	00000000	010200C0	0003	0	0	100	00000000	0	0	0
docker0	000011AC	00000000	0001	0	0	0	0000FFFF	0	0	0
eth0	000200C0	00000000	0001	0	0	100	00FFFFFF	0	0	0
]]
local TRIE = [[
Main:
  +-- 0.0.0.0/0 3 0 5
     |-- 172.17.0.1
        /32 host LOCAL
     |-- 192.0.2.0
        /24 link UNICAST
     |-- 192.0.2.7
        /32 host LOCAL
]]

check("the preferred way out", route.interface(ROUTE), "eth0")
check("no way out", route.interface("Iface Destination"), nil)
check("the address on that network", route.address(ROUTE, TRIE, "eth0"), "192.0.2.7")
check("the address of another interface", route.address(ROUTE, TRIE, "docker0"), "172.17.0.1")
check("an interface without one", route.address(ROUTE, TRIE, "wlan0"), nil)

testing.finish()
