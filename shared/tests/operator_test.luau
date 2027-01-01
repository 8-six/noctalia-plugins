--!strict

local testing = require("../../.tools/testing.luau")

local operator = require("../operator.luau")

local check = testing.check

local ON, AFTER = { NetfilterMode = 2 }, { NetfilterMode = 1 }

check("ufw is on", operator.isFirewallOn("# ufw\nENABLED=yes\n"), true)
check("ufw is off", operator.isFirewallOn("ENABLED=no\n"), false)
check("no ufw", operator.isFirewallOn(nil), false)
check("Vanilla OS leaves the tailnet to ufw", operator.leavesFirewall(ON, true, true), true)
check("not without ufw", operator.leavesFirewall(AFTER, true, false), false)
check("not on another system", operator.leavesFirewall(ON, false, true), false)
check("a choice of the user stays", operator.leavesFirewall({ NetfilterMode = 0 }, false, false), true)
check("a router needs the rules", operator.leavesFirewall({ AdvertiseRoutes = { "0.0.0.0/0" } }, true, true), false)
check("before the first login", operator.leavesFirewall(nil, true, true), true)
testing.finish()
