--!strict
-- Settings with a wrong value must not reach the drawing.

local testing = require("../../.tools/testing.luau")

local looks = require("../lib/look.luau")

local check = testing.check

local function from(settings: { [string]: any }): looks.Look
  return looks.from(function(key)
    return settings[key]
  end)
end

local look = from({ line_style = "wavy", tooltip = 3, legend = "top", pie_style = "bar" })
check("an unknown choice gives the default", { look.lineStyle, look.tooltip }, { "smooth", "all" })
check("a good value stays", look.legend, "top")
check("what only a card chooses does not come from a setting", look.pie, "donut")

local own = { lineStyle = "step", legend = "sideways", gauge = "ring", layout = "grid" }
local mine = looks.forCard(look, own)
check("a card chooses its line and its gauge", { mine.lineStyle, mine.gauge }, { "step", "ring" })
check("an invalid choice follows the settings", mine.legend, "top")
check("a card cannot change the layout", mine.layout, "summary")
check("the same inputs give the same table", looks.forCard(look, own) == mine, true)
check("no choices, no copy", looks.forCard(look, {}) == look, true)
check("a large chart has a longer legend", looks.detailed(look).legendRows > look.legendRows, true)

testing.finish()
