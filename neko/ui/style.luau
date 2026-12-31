--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

export type Config = {
  browsers: { string }, -- to choose from first; none for the most used
  confirmsClose: "people" | "always" | "never", -- "people" asks only while somebody watches
  showsPeople: boolean,
}

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  TRACK = shell.TRACK,
  ON = "tertiary", -- somebody who is connected, a check that passed

  -- The block of an open room: what is on it, and its first button, which has the colors the other way around.
  STAGE = { fill = "primary", ink = "on_primary" },

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  uiScale = shell.uiScale,
  motionSpeed = shell.motionSpeed,
  cardFill = shell.cardFill,
  border = card.border,
  inside = card.inside,
  cardLit = shell.cardLit,
}

local config: Config = { browsers = {}, confirmsClose = "people", showsPeople = true }

function M.follow()
  shell.follow()
  config = {
    browsers = noctalia.getConfig("browsers") or {},
    confirmsClose = noctalia.getConfig("confirm_close") or "people",
    showsPeople = noctalia.getConfig("show_people") ~= false,
  }
end

function M.config(): Config
  return config
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return card.draw({ key = key, gap = gap }, children)
end

return table.freeze(M)
