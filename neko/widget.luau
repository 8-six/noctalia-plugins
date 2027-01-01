--!strict
-- [[widget]] An icon that is faint while the room is closed, blinks while it opens or closes, and has the number of people beside it while it is open.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local mirror = require("./shared/mirror.luau")
local pulse = require("./shared/pulse.luau")
local room = require("./lib/room.luau")
local text = require("./ui/text.luau")

local ICON, GAP = 15, 4 -- as in the Monitor widget
local RESTING_MS = 60000

local blink = pulse.new(RESTING_MS)

local function colorOf(current: room.Room): string
  if current.work then
    return "primary"
  elseif current.problem then
    return "error"
  end

  return if current.state == "on" then "primary" else "on_surface_variant/0.5"
end

local function isShown(current: room.Room): boolean
  return noctalia.getConfig("always_show") ~= false
    or current.state == "on"
    or current.work ~= nil
    or current.problem ~= nil
end

local function paint(current: room.Room)
  local people = current.people or {}
  local glyph = noctalia.getConfig("glyph")
  local children = {
    pulse.glyph(blink, if type(glyph) == "string" and glyph ~= "" then glyph else "cat", ICON, colorOf(current)),
  }

  if current.state == "on" and noctalia.getConfig("show_browser") == true then
    table.insert(children, label.value(text.image(current.image), { key = "browser" }))
  end

  if #people > 0 and noctalia.getConfig("show_count") ~= false then
    table.insert(children, label.value(tostring(#people), { key = "count", fontWeight = "semibold" }))
  end

  barWidget.render(ui.row({ key = "status", gap = GAP, align = "center" }, children))
end

local function draw()
  local current = client.room() or room.empty("starting")
  local rows: { TooltipRow } = { { key = "Neko", value = text.state(current) } }

  if current.state == "on" then
    table.insert(rows, { key = noctalia.tr("browser"), value = text.image(current.image) })
    table.insert(rows, { key = noctalia.tr("people.title"), value = tostring(#(current.people or {})) })
  end

  pulse.set(blink, current.work ~= nil)
  paint(current)
  barWidget.setTooltip(rows)
  barWidget.setVisible(isShown(current))
end

function update()
  local current = client.room()

  if current and pulse.isMoving(blink) then
    paint(current)
  end
end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

mirror.watch(keys.ROOM, draw)
draw()
