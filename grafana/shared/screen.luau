--!strict
-- What the focused screen leaves for a panel, in the pixels that a panel draws in.

local FALLBACK = { width = 1920, height = 1080 }
local ABOVE = 96 -- the bar, its gap and the margin the host keeps
local BESIDE = 32 -- the least the host leaves on both sides

local M = {}

function M.room(uiScale: number): { width: number, height: number }
  local screen = FALLBACK

  for _, output in noctalia.outputs() do
    if output.focused then
      screen = { width = output.width, height = output.height }
    end
  end

  return { width = (screen.width - BESIDE) / uiScale, height = (screen.height - ABOVE) / uiScale }
end

return table.freeze(M)
