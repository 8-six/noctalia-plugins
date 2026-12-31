--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local FIRST_REDIRECT, FIRST_ERROR = 300, 400

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  TRACK = shell.TRACK,
  FONT = "monospace",
  ON = "tertiary", -- what works: a tool that is there, an answer that is good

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

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return card.draw({ key = key, gap = gap }, children)
end

-- Of a request by how it ended.
function M.statusColor(status: number?, hasFailed: boolean?): string
  if hasFailed or (status or 0) >= FIRST_ERROR then
    return "error"
  elseif status == nil then
    return "on_surface_variant"
  end

  return if status >= FIRST_REDIRECT then "secondary" else M.ON
end

return table.freeze(M)
