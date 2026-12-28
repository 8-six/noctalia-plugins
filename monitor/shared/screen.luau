--!strict
-- How large a panel can get, in the pixels that a panel draws in.

local FALLBACK = { width = 1920, height = 1080 }
local ABOVE = 96 -- the bar, its gap and the margin the host keeps
local BESIDE = 32 -- the least the host leaves on both sides
local SETTING, HEIGHT = "panel_max_height", 800 -- of the plugin, and its default

local M = {}

-- What the focused screen leaves, up to the height of the settings. Past that a panel scrolls.
function M.room(uiScale: number): { width: number, height: number }
  local screen = FALLBACK

  for _, output in noctalia.outputs() do
    if output.focused then
      screen = { width = output.width, height = output.height }
    end
  end

  local most = tonumber(noctalia.getConfig(SETTING)) or HEIGHT

  return { width = (screen.width - BESIDE) / uiScale, height = math.min((screen.height - ABOVE) / uiScale, most) }
end

return table.freeze(M)
