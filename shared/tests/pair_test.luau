--!strict

local testing = require("../../.tools/testing.luau")

local pair = require("../pair.luau")

local check = testing.check

check("nothing used has no block", pair.lit(0, 10), 0)
check("a little shows one", pair.lit(0.01, 10), 1)
check("the nearest block", pair.lit(0.62, 10), 6)
check("never more than there are", pair.lit(1.4, 10), 10)

testing.finish()
