--!strict
-- [[panel]] The processes under a tile for each resource. The arrows and Delete work as in the console.

local dashboards = require("./panel/dashboard.luau")
local focus = require("./panel/focus.luau")

local dashboard = dashboards.new("focus", focus.design)

function onOpen()
  dashboards.open(dashboard)
end

function onClose()
  dashboards.close(dashboard)
end

function onExit()
  dashboards.close(dashboard)
end

function onConfigChanged()
  dashboards.follow(dashboard)
end

function onFrameTick(deltaMs: any)
  dashboards.frame(dashboard, tonumber(deltaMs) or 16)
end

function onKey(chord: string, isPressed: boolean)
  if isPressed then
    dashboards.onKey(dashboard, chord)
  end
end

function onMenu(action: string, context: string)
  dashboards.onMenu(dashboard, action, context)
end
