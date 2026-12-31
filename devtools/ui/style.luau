--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  TRACK = shell.TRACK,
  FONT = "monospace",

  follow = shell.follow,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  border = card.border,
  inside = card.inside,
  cardLit = shell.cardLit,
}

function M.card(key: string, children: { UiNode }, gap: number?, accent: string?): UiNode
  return card.draw({ key = key, gap = gap, accent = accent }, children)
end

return table.freeze(M)
