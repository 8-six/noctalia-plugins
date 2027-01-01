--!strict
-- [[widget]] An icon that is faint until something of the plugin runs: a capture, or a browser it opened. It blinks while
-- a tool downloads or a capture starts.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local mirror = require("./shared/mirror.luau")
local pulse = require("./shared/pulse.luau")
local sessions = require("./lib/session.luau")
local text = require("./ui/text.luau")

local ICON = 15 -- as in the Monitor widget
local GLYPH = "tools"
local RESTING_MS = 60000

local blink = pulse.new(RESTING_MS)

local function isPreparing(session: sessions.Session): boolean
  return session.work ~= nil or session.capture.state == "starting"
end

local function colorOf(session: sessions.Session): string
  if isPreparing(session) then
    return "primary"
  elseif session.problem then
    return "error"
  end

  return if sessions.isInUse(session) then "primary" else "on_surface_variant/0.5"
end

local function paint(session: sessions.Session)
  local glyph = noctalia.getConfig("glyph")
  local name = if type(glyph) == "string" and glyph ~= "" then glyph else GLYPH

  barWidget.render(ui.row({ key = "status", align = "center" }, {
    pulse.glyph(blink, name, ICON, colorOf(session)),
  }))
end

local function draw()
  local session = client.session()
  local rows: { TooltipRow } = { { key = noctalia.tr("pages.traffic"), value = text.capture(session) } }

  for _, profile in session.profiles do
    if profile.state == "open" then
      table.insert(rows, { key = profile.name, value = text.profile(profile) })
    end
  end

  pulse.set(blink, isPreparing(session))
  paint(session)
  barWidget.setTooltip(rows)
end

function update()
  if pulse.isMoving(blink) then
    paint(client.session())
  end
end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

mirror.watch(keys.SESSION, draw)
draw()
