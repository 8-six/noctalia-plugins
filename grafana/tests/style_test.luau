--!strict
-- Sizes follow the shell, and nothing the host scales is scaled twice.

local testing = require("../../.tools/testing.luau")

local style = require("../ui/style.luau")

local check = testing.check

local settings: { [string]: any } = {}
local host = noctalia :: any

host.getSetting = function(path: string): any
  return settings[path]
end

local function under(values: { [string]: any }, ownTextScale: number?)
  settings = values
  style.follow(ownTextScale or 1)
end

under({})
check("a corner is the token by default", style.radius(style.RADIUS.xl), style.RADIUS.xl)
check("a pill is round by default", style.round(24), 12)
check("cards are opaque by default", style.cardFill(), "surface_container/1")
check("plain text leaves its size to the shell", style.TYPE.body, nil)

under({ ["shell.corner_radius_scale"] = 0 })
check("square corners", { style.radius(style.RADIUS.xl), style.round(24) }, { 0, 0 })

under({ ["shell.corner_radius_scale"] = 2 })
check("a rounder corner is scaled once", style.radius(style.RADIUS.xl), 2 * style.RADIUS.xl)
check("a pill is never more than round", style.round(24), 12)

under({ ["accessibility.ui_scale"] = 1.5, ["accessibility.font_scale"] = 1.5 })
check("the UI scale is left to the host", { style.radius(style.RADIUS.md), style.SPACE.md }, { 6, 12 })
check("the font scale of a text is left to the host", style.TYPE.title, 16)
check("room for text follows the font scale", style.text(20), 30)
check("the screen is measured in what a plugin draws in", style.fromScreen(1500), 1000)

under({}, 1.2)
check("the plugin's own text scale names every size", { style.TYPE.body or 0, style.TYPE.caption }, { 17, 15.5 })

under({ ["shell.panel.transparency_mode"] = "glass", ["shell.card_borders"] = false })
check("cards are as see-through as the shell's", style.cardFill(), "surface_container/0.65")
check("no outline when the shell has none", style.hasCardBorders(), false)

testing.finish()
