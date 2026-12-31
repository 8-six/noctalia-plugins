--!strict
-- [[panel]] The converter.

local app = require("./panel/app.luau")

local window = app.new({ page = "converter", width = 480, height = 460 }) -- the size of the manifest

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
