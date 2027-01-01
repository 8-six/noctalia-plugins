--!strict

local testing = require("../../.tools/testing.luau")

local options = require("../widget/options.luau")

local check = testing.check

local function read(settings: { [string]: any }, isVertical: boolean?): options.Options
  return options.read(function(key)
    return settings[key]
  end, isVertical == true)
end

local plain = read({})
check("blocks beside the icon", { plain.design, plain.position } :: { string }, { "blocks", "right" })
check("six of them", { plain.count, plain.length, plain.thickness, plain.gap }, { 6, 5, 10, 2 })
check("without the disk", plain.resources, { "processor", "memory", "graphics" } :: { options.Resource })
check("without a number", plain.hasNumber, false)
check("a design of numbers has them", read({ design = "number" }).hasNumber, true)
check("what cannot be drawn", read({ blocks = 900, block_length = 0 }).count, 30)
check(
  "the order does not depend on the settings",
  read({ show_memory = false, show_disk = true }).resources,
  {
    "processor",
    "graphics",
    "disk",
  } :: { options.Resource }
)

local old = read({ design = "underline" })
check("the old name of a bar under the icon", { old.design, old.position } :: { string }, { "bar", "below" })
check("a choice comes first", read({ design = "underline", position = "left" }).position, "left")

local side = read({}, true)
check("under the icon in a bar at the side", side.position, "below")
check("in whole pixels that fit", { side.length, side.gap }, { 3, 1 })
check("what goes along the bar keeps its size", read({ direction = "up" }, true).length, 5)
check("what goes across it does not", read({ direction = "up", design = "bar", bar_length = 90 }).length, 24)

check("nothing", options.lit(0, 6), 0)
check("almost nothing", options.lit(0.01, 6), 1)
check("half", options.lit(0.5, 6), 3)
check("more than all", options.lit(1.4, 6), 6)
testing.finish()
