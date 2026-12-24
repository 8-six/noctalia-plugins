--!strict
-- [[panel]] The dashboard attached to the bar.
--
-- noctalia msg plugin 8-six/grafana:dashboard all view grid|connections|connection|add[:query]
-- noctalia msg plugin 8-six/grafana:dashboard all edit|detail|focus <card> | import <link>

local app = require("./panel/app.luau")

local WIDTH = 820 -- as in plugin.toml

local dashboard = app.new("panel", false, WIDTH)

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
