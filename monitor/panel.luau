--!strict
-- [[panel]] The whole computer on one screen. The arrows pick a process, and Delete, pressed twice, ends it.

local console = require("./panel/console.luau")
local dashboards = require("./panel/dashboard.luau")

local dashboard = dashboards.new("panel", console.design)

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
