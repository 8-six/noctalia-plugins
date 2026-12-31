--!strict
-- [[panel]] The containers and their logs.

local app = require("./panel/app.luau")

local window = app.new({ page = "containers", width = 480, height = 560 }) -- the size of the manifest

function onOpen(context: string?)
  window.open(context)
end

function onClose()
  window.leave()
end

function onExit()
  window.leave()
end

function onConfigChanged()
  window.follow()
end

function onKey(chord: string, isPressed: boolean)
  window.key(chord, isPressed)
end
