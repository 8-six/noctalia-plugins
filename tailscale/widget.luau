--!strict
-- [[widget]] An icon that says whether the tailnet is on, in color while the traffic leaves by an exit node, and beside
-- it what the user wants to read there.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local mirror = require("./shared/mirror.luau")
local network = require("./lib/network.luau")
local text = require("./ui/text.luau")

local ICON, GAP = 15, 4 -- as in the Monitor widget
local NAME = 120 -- the most the name of an exit node takes
local RESTING_MS = 60000

local function colorOf(current: network.Network): string
  local exit = network.exit(current)

  if current.state ~= "running" then
    return "on_surface_variant/0.5"
  elseif exit == nil then
    return "on_surface"
  end

  return if exit.isOnline then "primary" else "error"
end

local function beside(current: network.Network): string?
  local wanted = noctalia.getConfig("beside")

  if current.state ~= "running" then
    return nil
  elseif wanted == "devices" then
    return tostring(network.onlineCount(current.devices))
  end

  return if wanted == "exit" and network.exit(current) then text.exit(current) else nil
end

local function draw()
  local current = client.network() or network.empty("starting")
  local rows: { TooltipRow } = { { key = "Tailscale", value = text.state(current) } }

  if current.state == "running" then
    table.insert(rows, { key = noctalia.tr("exit.title"), value = text.exit(current) })
    table.insert(rows, { key = noctalia.tr("devices.title"), value = text.online(current.devices) })
  end

  local glyph = noctalia.getConfig("glyph")
  local words = beside(current)
  local children = {
    ui.glyph({
      key = "icon",
      name = if type(glyph) == "string" and glyph ~= "" then glyph else "grid-dots",
      size = ICON,
      color = colorOf(current),
    }),
  }

  if words then
    table.insert(children, label.value(words, { key = "words", maxWidth = NAME }))
  end

  barWidget.render(ui.row({ key = "status", gap = GAP, align = "center" }, children))
  barWidget.setTooltip(rows)
  barWidget.setVisible(noctalia.getConfig("always_show") ~= false or current.state == "running")
end

function update() end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

noctalia.setUpdateInterval(RESTING_MS)
mirror.watch(keys.NETWORK, draw)
draw()
