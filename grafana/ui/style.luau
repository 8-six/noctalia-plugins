--!strict
-- Spacing, type and corner scales, shared by every surface.

local MAX_CORNER_SCALE = 2
local FULL = 999

local CORNERS = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16, xl = 20, xxl = 28 })

local TYPE = table.freeze({
  hero = 34, -- the number a card is about
  value = 22, -- one of several numbers
  title = 17, -- screen title
  body = 13,
  label = 12,
  caption = 11,
})

local M = {
  SPACE = table.freeze({ xs = 4, sm = 8, md = 12, lg = 16, xl = 24 }),
  TYPE = table.clone(TYPE), -- under the text scale of the settings
  CORNER = CORNERS,
  FULL = FULL,
}

-- Every surface of a script shares one text scale, so it is applied here and not passed around.
function M.setTextScale(scale: number)
  local sizes: { [string]: number } = M.TYPE :: any

  for name, size in TYPE :: any do
    sizes[name] = math.floor(size * scale * 2 + 0.5) / 2
  end
end

-- A corner in pixels under the shell's corner scale (0 square, 1 default, 2 rounder).
function M.radius(corner: number, scale: number): number
  return if corner >= FULL then corner else math.floor(corner * scale + 0.5)
end

function M.cornerScale(): number
  local scale = tonumber(noctalia.getSetting("shell.corner_radius_scale"))
  return math.clamp(scale or 1, 0, MAX_CORNER_SCALE)
end

return table.freeze(M)
