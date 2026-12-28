--!strict
-- [[panel]] The dashboard attached to the bar.

local app = require("./panel/app.luau")

local WIDTH = 960 -- as in plugin.toml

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

-- Without it, the host would load the script again and leave the open panel still.
function onConfigChanged()
  dashboard.configure()
end

function onKey(chord: string, isPressed: boolean)
  if isPressed then
    dashboard.key(chord)
  end
end

-- noctalia msg plugin 8-six/grafana:dashboard all view grid|connections|connection|add[:query]
-- noctalia msg plugin 8-six/grafana:dashboard all edit|detail|focus <card> | import <link>
function onIpc(event: string, payload: any)
  dashboard.ipc(event, tostring(payload or ""))
end
