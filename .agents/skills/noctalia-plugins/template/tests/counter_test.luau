--!strict

local testing = require("../../.tools/testing.luau")

local counter = require("../lib/counter.luau")

testing.check("a number is kept", counter.parse(3), 3)
testing.check("text starts at zero", counter.parse("3"), 0)
testing.check("a negative number starts at zero", counter.parse(-1), 0)

testing.finish()
