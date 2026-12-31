--!strict
-- The looks of the plugin, over what the shell scales. Call `follow` before drawing and when the configuration changes.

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
  -- As in the other plugins here, which are denser than the shell's cards.
  GAP = table.freeze({ mark = 2, icon = 6, block = 10, card = 14 }),
  TRACK = shell.TRACK,
  ON = "tertiary", -- somebody who is connected, a check that passed

  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  uiScale = shell.uiScale,
  motionSpeed = shell.motionSpeed,
  cardFill = shell.cardFill,
  hasCardBorders = shell.hasCardBorders,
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
      border = if shell.hasCardBorders() then "outline_variant" else nil,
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

-- What a card of this width has for its content.
function M.inside(width: number): number
  return width - 2 * M.GAP.card
end

function M.card(key: string, children: { UiNode }, gap: number?): UiNode
  return ui.column({
    key = key,
    gap = gap or M.GAP.block,
    padding = M.GAP.card,
    radius = shell.radius(tokens.RADIUS.xl),
    fill = shell.cardFill(),
    border = if shell.hasCardBorders() then "outline_variant" else nil,
    align = "stretch",
  }, children)
end

return table.freeze(M)
