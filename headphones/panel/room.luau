--!strict
-- Whether a page fits on the screen. A script cannot measure what it draws, so the height is worked out from what each
-- page took at the normal text size, and grows with the text.

local headset = require("../lib/headset.luau")
local screen = require("../shared/screen.luau")
local style = require("../ui/style.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local OUTSIDE = 80 -- the bar, the margin at the other end and the panel's padding
local TALLEST = 1000 - 2 * tokens.PANEL_PADDING -- of the manifest
local LINE = 49
local HEIGHTS: { [views.Page]: number } = { main = 410, equalizer = 340, keys = 85, more = 545 }
local SCENES = 112 -- what they add to the main page
local STACKED = 275 -- what the modes, the sides of the battery and the tiles add to it, one per row, when the text is large
local NOTICE = 150

local M = {}

-- The height to scroll in, or nil when the page fits.
function M.scrollHeight(page: views.Page, current: headset.Headset, hasNotice: boolean): number?
  if current.status ~= "ready" then
    return nil
  end

  local height = HEIGHTS[page]

  if page == "main" then
    height += if next(current.features.scenes) then SCENES else 0

    if style.isTextLarge() then
      height += STACKED
    end
  elseif page == "keys" then
    height += (#current.features.keys + 1) * LINE
  end

  if hasNotice then
    height += NOTICE
  end

  local room = math.min(screen.size(style.uiScale()).height - OUTSIDE, TALLEST)

  return if height * style.textScale() > room then room else nil
end

return table.freeze(M)
