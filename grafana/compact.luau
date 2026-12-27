--!strict
-- [[panel]] The values of every card in a narrow column. What needs more room opens the dashboard.

local app = require("./panel/app.luau")

local WIDTH = 400 -- as in plugin.toml

local dashboard = app.new("compact", false, WIDTH)

function onOpen(context: any)
  dashboard.open(context)
end

function onClose()
  dashboard.close()
end

function onFrameTick(deltaMs: any)
  dashboard.frame(tonumber(deltaMs) or 16)
end

function update()
  dashboard.second()
end

-- Without it, the host would load the script again and leave the open panel still.
function onConfigChanged()
  dashboard.configure()
end

-- noctalia msg plugin 8-six/grafana:compact all view grid|connections|connection|add[:query]
-- noctalia msg plugin 8-six/grafana:compact all edit|detail|focus <card> | import <link>
function onIpc(event: string, payload: any)
  dashboard.ipc(event, tostring(payload or ""))
end
