--!strict
-- [[panel]] The whole computer on one screen. The arrows pick a process, and Delete, pressed twice, ends it.

local apps = require("./panel/app.luau")
local console = require("./panel/console.luau")
local selections = require("./panel/selection.luau")

local app: apps.App
local selection = selections.new(function()
  apps.draw(app)
end)

app = apps.new("panel", function(view)
  return console.draw(selection, view)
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
