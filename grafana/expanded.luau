--!strict
-- [[panel]] The same dashboard, larger, in the middle of the screen.
--
-- noctalia msg plugin 8-six/grafana:expanded all view grid|connections|connection|add[:query]
-- noctalia msg plugin 8-six/grafana:expanded all edit|detail|focus <card> | import <link>

local app = require("./panel/app.luau")

local WIDTH = 1400 -- as in plugin.toml

local dashboard = app.new("expanded", true, WIDTH)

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

function onIpc(event: string, payload: any)
  dashboard.ipc(event, tostring(payload or ""))
end

function onCardMenu(action: string, id: any)
  dashboard.cardMenu(action, tostring(id))
end
