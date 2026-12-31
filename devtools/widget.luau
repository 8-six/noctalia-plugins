--!strict
-- [[widget]] An icon that is faint until something of the plugin runs: a capture, or a browser it opened.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local mirror = require("./shared/mirror.luau")
local sessions = require("./lib/session.luau")
local text = require("./ui/text.luau")

local ICON = 15 -- as in the Monitor widget
local GLYPH = "tools"
local RESTING_MS = 60000

local function colorOf(session: sessions.Session): string
  if session.problem then
    return "error"
  end

  return if sessions.isInUse(session) then "primary" else "on_surface_variant/0.5"
end

local function draw()
  local session = client.session()
  local rows: { TooltipRow } = { { key = noctalia.tr("pages.traffic"), value = text.capture(session) } }
  local glyph = noctalia.getConfig("glyph")

  for _, profile in session.profiles do
    if profile.state == "open" then
      table.insert(rows, { key = profile.name, value = text.profile(profile) })
    end
  end

  barWidget.render(ui.row({ key = "status", align = "center" }, {
    ui.glyph({
      key = "icon",
      name = if type(glyph) == "string" and glyph ~= "" then glyph else GLYPH,
      size = ICON,
      color = colorOf(session),
    }),
  }))
  barWidget.setTooltip(rows)
end

function update() end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

noctalia.setUpdateInterval(RESTING_MS)
mirror.watch(keys.SESSION, draw)
draw()
