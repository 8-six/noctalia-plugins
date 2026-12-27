--!strict
-- [[panel]] A graph for each resource.

local apps = require("./panel/app.luau")
local graphs = require("./panel/graphs.luau")

local app = apps.new("graphs", graphs.draw)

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
