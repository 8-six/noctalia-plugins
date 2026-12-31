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
local LINE = 40
local HEIGHTS: { [views.Page]: number } = { main = 425, equalizer = 475, buttons = 100, more = 605 }
local SCENES = 140 -- what they add to the main page
local NOTICE = 130

local M = {}

-- The height to scroll in, or nil when the page fits.
function M.scrollHeight(page: views.Page, current: headset.Headset, hasNotice: boolean): number?
  if current.status ~= "ready" then
    return nil
  end

  local height = HEIGHTS[page]

  if page == "main" then
    height += if next(current.features.scenes) then SCENES else 0
  elseif page == "buttons" then
    height += #current.features.keys * LINE
  end

  if hasNotice then
    height += NOTICE
  end

  local room = math.min(screen.size(style.uiScale()).height - OUTSIDE, TALLEST)

  return if height * style.textScale() > room then room else nil
end

return table.freeze(M)
