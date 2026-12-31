--!strict
-- [[panel]] What is running and the tools, each on a page of its own. A page can also open as a window.

local app = require("./panel/app.luau")

local panel = app.new({ page = "home", width = 400 }) -- the width of the manifest

function onOpen(context: string?)
  panel.open(context)
end

function onClose()
  panel.leave()
end

function onExit()
  panel.leave()
end

function onConfigChanged()
  panel.follow()
end

function onKey(chord: string, isPressed: boolean)
  panel.key(chord, isPressed)
end
