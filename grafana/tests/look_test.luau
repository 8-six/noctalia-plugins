--!strict
-- Settings with a wrong value must not reach the drawing.

local testing = require("../../.tools/testing.luau")

local looks = require("../lib/look.luau")
local tokens = require("../shared/tokens.luau")

local check = testing.check

local function from(settings: { [string]: any }): looks.Look
  return looks.from(function(key)
    return settings[key]
  end)
end

local look = from({ card_outline = "yes", line_width = 40, line_style = "wavy", legend = "bottom", card_gap = 4 })
check("a wrong type gives the default", look.hasOutline, true)
check("a number stays in its range", look.lineWidth, 5)
check("an unknown choice gives the default", look.lineStyle, "smooth")
check("a good value stays", { look.legend, look.gap }, { "bottom", 4 } :: { any })

check("sizes follow the shell", { look.corner, look.padding, look.columnRadius }, {
  tokens.RADIUS.xl,
  tokens.CARD_PADDING,
  tokens.RADIUS.sm,
})
check("a size already chosen stays", from({ card_radius = 20, card_padding = 16 }).corner, 20)
check("a square corner is a choice too", from({ card_radius = 0 }).corner, 0)

local own = { lineStyle = "step", legend = "sideways", gap = 30 }
local mine = looks.forCard(look, own)
check("a card chooses its line", mine.lineStyle, "step")
check("an invalid choice follows the settings", mine.legend, "bottom")
check("a card cannot change the layout", mine.gap, 4)
check("the same inputs give the same table", looks.forCard(look, own) == mine, true)
check("no choices, no copy", looks.forCard(look, {}) == look, true)
check("a large chart has a longer legend", looks.detailed(look).legendRows > look.legendRows, true)

check("the palette stays for one color per value", from({ palette = "warm" }).palette, "warm")
check("fewer colors win over the palette", from({ palette = "warm", colors = "neutral" }).palette, "neutral")

testing.finish()
