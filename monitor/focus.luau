--!strict
-- [[panel]] The processes under a tile for each resource. The arrows and Delete work as in the console.

local apps = require("./panel/app.luau")
local focus = require("./panel/focus.luau")
local selections = require("./panel/selection.luau")

local app: apps.App
local selection = selections.new(function()
  apps.draw(app)
end)

app = apps.new("focus", function(view)
  return focus.draw(selection, view)
end)

function onOpen()
  selections.reset(selection)
  apps.open(app)
end

function onClose()
  apps.close(app)
end

function onExit()
  apps.close(app)
end

function onConfigChanged()
  apps.follow(app)
end

function onKey(chord: string, isPressed: boolean)
  if isPressed then
    selections.onKey(selection, chord)
  end
end
