--!strict

local testing = require("../../.tools/testing.luau")

local headset = require("../lib/headset.luau")
local noise = require("../lib/noise.luau")
local sample = require("./sample.luau")

local check = testing.check

check("transparency follows noise cancelling", noise.next("anc"), "transparency")
check("normal follows transparency", noise.next("transparency"), "off")
check("and noise cancelling comes back", noise.next("off"), "anc")

check("only the scenes that they have", noise.scenes(sample.headset("a", "ready").features), { "adaptive", "travel" })

local last: headset.Noise = { mode = "anc", scene = "travel", level = 2 }
check("noise cancelling comes back with its scene", noise.withScene({ mode = "anc" }, last), last)
check("a scene that was picked stays", noise.withScene({ mode = "anc", scene = "wind" }, last), {
  mode = "anc",
  scene = "wind",
})
check("transparency has no scene", noise.withScene({ mode = "transparency" }, last), { mode = "transparency" })
check("without an earlier scene the headphones choose", noise.withScene({ mode = "anc" }), { mode = "anc" })

testing.finish()
