--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

export type Config = {
  hasHistoryButton: boolean,
  usesInCards: number,
  hasTimes: boolean,
  hasLastUse: boolean,
  recentUses: number,
  openCard: "last" | "first" | "none",
  hasServers: boolean,
  cardFill: "tinted" | "outline" | "plain",
  lastUseColor: string,
  serversColor: string,
}

local BRIGHT = 0.5 -- the lightness from which a color takes dark text
local INKS: { [string]: string? } = {
  primary = "on_primary",
  secondary = "on_secondary",
  tertiary = "on_tertiary",
  error = "on_error",
}

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  GOOD = "tertiary", -- a key that works, and words that were copied

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  cardFill = shell.cardFill,
  border = card.border,
  inside = card.inside,
  cardLit = shell.cardLit,
}

local config: Config = {
  hasHistoryButton = true,
  usesInCards = 2,
  hasTimes = true,
  hasLastUse = false,
  recentUses = 0,
  openCard = "last",
  hasServers = true,
  cardFill = "tinted",
  lastUseColor = "primary",
  serversColor = "on_surface_variant",
}

local function color(key: string, default: string): string
  local chosen = noctalia.getConfig(key)

  return if type(chosen) == "string" and chosen ~= "" then chosen else default
end

function M.follow()
  shell.follow()
  config = {
    hasHistoryButton = noctalia.getConfig("history_button") ~= false,
    usesInCards = tonumber(noctalia.getConfig("uses_in_cards")) or 2,
    hasTimes = noctalia.getConfig("times_in_cards") ~= false,
    hasLastUse = noctalia.getConfig("last_use") == true,
    recentUses = tonumber(noctalia.getConfig("recent_uses")) or 0,
    openCard = noctalia.getConfig("open_card") or "last",
    hasServers = noctalia.getConfig("show_servers") ~= false,
    cardFill = noctalia.getConfig("card_fill") or "tinted",
    lastUseColor = color("color_last_use", "primary"),
    serversColor = color("color_servers", "on_surface_variant"),
  }
end

function M.config(): Config
  return config
end

-- An icon that the user may have changed.
function M.glyph(name: string, default: string): string
  local chosen = noctalia.getConfig(`glyph_{name}`)

  return if type(chosen) == "string" and chosen ~= "" then chosen else default
end

-- The host takes an alpha after the name of a role, and inside the number of any other color.
function M.tint(chosen: string, alpha: number): string
  if string.sub(chosen, 1, 1) == "#" then
    return string.format("%s%02x", string.sub(chosen, 1, 7), math.round(alpha * 255))
  end

  return `{chosen}/{alpha}`
end

-- What can be read on a color.
function M.ink(chosen: string): string
  local red, green, blue = string.match(chosen, "^#(%x%x)(%x%x)(%x%x)")

  if red and green and blue then
    local light = 0.299 * (tonumber(red, 16) :: number)
      + 0.587 * (tonumber(green, 16) :: number)
      + 0.114 * (tonumber(blue, 16) :: number)

    return if light / 255 > BRIGHT then "#1b1b1f" else "#ffffff"
  end

  return INKS[chosen] or "surface"
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return card.draw({ key = key, gap = gap }, children)
end

return table.freeze(M)
