--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

export type Config = {
  pinned: { string }, -- names of devices
  shownDevices: number,
  showsOffline: boolean, -- among the first devices
  showsTraffic: boolean,
}

-- The colors of a block that is on.
export type Block = { fill: string, border: string?, ink: string, mark: string, lit: string }

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  ON = "tertiary", -- a device that answers

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  uiScale = shell.uiScale,
  cardFill = shell.cardFill,
  border = card.border,
  inside = card.inside,
  cardLit = shell.cardLit,
}

local isQuiet = false
local config: Config = { pinned = {}, shownDevices = 6, showsOffline = true, showsTraffic = true }

function M.follow()
  shell.follow()
  isQuiet = noctalia.getConfig("main_block") == "quiet"
  config = {
    pinned = noctalia.getConfig("pinned") or {},
    shownDevices = noctalia.getConfig("shown_devices") or 6,
    showsOffline = noctalia.getConfig("show_offline") ~= false,
    showsTraffic = noctalia.getConfig("show_traffic") ~= false,
  }
end

function M.config(): Config
  return config
end

function M.block(color: string): Block
  if isQuiet then
    return { fill = `{color}/0.12`, border = color, ink = "on_surface", mark = color, lit = `{color}/0.2` }
  end

  return { fill = color, border = nil, ink = `on_{color}`, mark = `on_{color}`, lit = `{color}/0.88` }
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return card.draw({ key = key, gap = gap }, children)
end

return table.freeze(M)
