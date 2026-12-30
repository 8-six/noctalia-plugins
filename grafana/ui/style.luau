--!strict
-- Sizes that have no token in a prop, over what the shell scales. Call `follow` before drawing and when the configuration
-- changes. See shared/tokens.luau for what to try first.

local shell = require("../shared/shell.luau")
local tokens = require("../shared/tokens.luau")

type Sizes = {
  header: number, -- one of several numbers
  title: number, -- of a screen
  body: number?, -- nil at the normal size, which leaves the prop out: the shell's own size applies
  caption: number,
  dense: number, -- what stands beside a value
  mini: number, -- axes, legends and hints
}

local SPACE, TYPE = tokens.SPACE, tokens.TYPE

local SIZES: { [string]: number? } = {
  header = TYPE.header,
  title = TYPE.title,
  body = TYPE.body,
  caption = TYPE.caption,
  dense = TYPE.dense,
  mini = TYPE.mini,
}

local M = {
  SPACE = table.freeze({ xs = SPACE.xs, sm = SPACE.sm, md = SPACE.md, lg = SPACE.lg, xl = 2 * SPACE.md }),
  TYPE = (table.clone(SIZES) :: any) :: Sizes, -- under the text scale of the plugin's settings
  RADIUS = tokens.RADIUS,
  TRACK = shell.TRACK,
  LINE = tokens.LINE,
  FOCUS_BORDER = tokens.FOCUS_BORDER,
  THICK_BORDER = tokens.THICK_BORDER,
  CONTROL = tokens.CONTROL,
  GLYPH = table.freeze({ xs = TYPE.mini, sm = TYPE.body, lg = TYPE.header, xl = 2 * TYPE.title }), -- md is the default

  stamp = shell.stamp,
  radius = shell.radius,
  softened = shell.softened,
  round = shell.round,
  text = shell.text,
  isTextLarge = shell.isTextLarge,
  uiScale = shell.uiScale,
  hasCardBorders = shell.hasCardBorders,
  cardFill = shell.cardFill,
  cardLit = shell.cardLit,
}

local hasInputBorders = true

M.TYPE.body = nil

-- `ownTextScale` is the text size of the plugin's settings.
function M.follow(ownTextScale: number)
  shell.follow(ownTextScale)
  hasInputBorders = noctalia.getSetting("shell.input_borders") ~= false
  local sizes: { [string]: number? } = M.TYPE :: any

  for name, size in SIZES do
    sizes[name] = math.floor(size * ownTextScale * 2 + 0.5) / 2
  end

  if ownTextScale == 1 then
    M.TYPE.body = nil
  end
end

function M.hasInputBorders(): boolean
  return hasInputBorders
end

return table.freeze(M)
