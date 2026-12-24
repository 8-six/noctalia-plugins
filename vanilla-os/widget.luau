--!strict
-- [[widget]] An icon while the system wants something, and nothing in the bar otherwise. A click opens
-- the panel.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local snapshot = require("./lib/snapshot.luau")
local text = require("./ui/text.luau")

local QUIET: { [snapshot.Phase]: boolean? } = { unsupported = true, unknown = true, current = true }

local function draw()
  local current = client.snapshot()
  local isShown = noctalia.getConfig("always_show") == true or (current ~= nil and QUIET[current.phase] == nil)
  barWidget.setVisible(isShown)

  if not isShown then
    return
  end

  local phase: snapshot.Phase = if current then current.phase else "unknown"
  local look = text.look(phase)
  barWidget.render(ui.glyph({ key = phase, name = look.glyph, color = look.color }))
  barWidget.setTooltip(`{noctalia.tr("title")} · {text.title(phase)}`)
end

function onClick()
  client.openPanel()
end

noctalia.state.watch(keys.SNAPSHOT, draw)
draw()
