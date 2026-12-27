--!strict
-- [[panel]] The numbers that matter in a narrow column.

local apps = require("./panel/app.luau")
local compact = require("./panel/compact.luau")

local app = apps.new("compact", compact.draw)

function onOpen()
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
