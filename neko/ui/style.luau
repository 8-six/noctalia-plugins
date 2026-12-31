--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

local card = require("../shared/card.luau")
local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

export type Config = {
  browsers: { string }, -- to choose from first; none for the most used
  confirmsClose: "people" | "always" | "never", -- "people" asks only while somebody watches
  showsPeople: boolean,
  showsSpeed: boolean,
}

-- The colors of the block of an open room.
export type Stage = {
  fill: string,
  border: string?,
  ink: string,
  mark: string,
  button: string, -- the first one
  buttonInk: string,
}

local M = {
  SPACE = tokens.SPACE,
  RADIUS = tokens.RADIUS,
  TYPE = tokens.TYPE,
  CONTROL = tokens.CONTROL,
  GAP = card.GAP,
  TRACK = shell.TRACK,
  ON = "tertiary", -- somebody who is connected, a check that passed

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

local isQuiet = false
local config: Config = { browsers = {}, confirmsClose = "people", showsPeople = true, showsSpeed = true }

function M.follow()
  shell.follow()
  isQuiet = noctalia.getConfig("main_block") == "quiet"
  config = {
    browsers = noctalia.getConfig("browsers") or {},
    confirmsClose = noctalia.getConfig("confirm_close") or "people",
    showsPeople = noctalia.getConfig("show_people") ~= false,
    showsSpeed = noctalia.getConfig("show_speed") ~= false,
  }
end

function M.config(): Config
  return config
end

function M.stage(): Stage
  if isQuiet then
    return {
      fill = shell.cardFill(),
      border = card.border(),
      ink = "on_surface",
      mark = "primary",
      button = "primary",
      buttonInk = "on_primary",
    }
  end

  return {
    fill = "primary",
    border = nil,
    ink = "on_primary",
    mark = "on_primary",
    button = "on_primary",
    buttonInk = "primary",
  }
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return card.draw({ key = key, gap = gap }, children)
end

return table.freeze(M)
