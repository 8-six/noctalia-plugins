--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

local HOT = 0.9 -- from where there is almost nothing left
local ACCOUNTS = { "primary", "secondary", "tertiary" }

local M = {
  HOT = HOT,
  SPACE = tokens.SPACE,
  TYPE = tokens.TYPE,
  GAP = card.GAP,

  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  follow = shell.follow,
  inside = card.inside,
}

local function chosen(key: string, default: string): string
  local value = noctalia.getConfig(key)

  return if type(value) == "string" and value ~= "" then value else default
end

function M.five(share: number): string
  return if share >= HOT then "error" else chosen("color_five", "primary")
end

function M.week(share: number): string
  return if share >= HOT then "error" else chosen("color_week", "tertiary")
end

function M.account(index: number): string
  return ACCOUNTS[(index - 1) % #ACCOUNTS + 1]
end

-- The host takes an alpha after the name of a role, and inside the number of any other color.
function M.tint(color: string, alpha: number): string
  if string.sub(color, 1, 1) == "#" then
    return string.format("%s%02x", string.sub(color, 1, 7), math.round(alpha * 255))
  end

  return `{color}/{alpha}`
end

function M.card(key: string, color: string, children: { UiNode }): UiNode
  local node = card.draw({ key = key, gap = tokens.SPACE.md }, children)
  node.props.fill = M.tint(color, 0.1)
  node.props.border = if card.border() then M.tint(color, 0.5) else nil

  return node
end

return table.freeze(M)
