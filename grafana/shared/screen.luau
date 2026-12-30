--!strict
-- How large a panel can get, in the pixels that a panel draws in.

local FALLBACK = { width = 1920, height = 1080 }
local ABOVE = 96 -- the bar, its gap and the margin the host keeps
local BESIDE = 32 -- the least the host leaves on both sides
local SETTING, HEIGHT = "panel_max_height", 800 -- of the plugin, and its default

local M = {}

-- Of the focused screen, or of the first one while none has the focus.
function M.size(uiScale: number): { width: number, height: number }
  local outputs = noctalia.outputs()
  local chosen: { width: number, height: number } = outputs[1] or FALLBACK

  for _, output in outputs do
    if output.focused then
      chosen = output
    end
  end

  return { width = chosen.width / uiScale, height = chosen.height / uiScale }
end

-- What that screen leaves, up to the height of the settings. Past that a panel scrolls.
function M.room(uiScale: number): { width: number, height: number }
  local screen = M.size(uiScale)
  local most = tonumber(noctalia.getConfig(SETTING)) or HEIGHT

  return { width = screen.width - BESIDE / uiScale, height = math.min(screen.height - ABOVE / uiScale, most) }
end

return table.freeze(M)
