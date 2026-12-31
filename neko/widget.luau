--!strict
-- [[widget]] An icon that is faint while the room is closed, and has the number of people beside it while it is open.

local client = require("./lib/client.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local mirror = require("./shared/mirror.luau")
local room = require("./lib/room.luau")
local text = require("./ui/text.luau")

local ICON, GAP = 15, 4 -- as in the Monitor widget
local RESTING_MS = 60000

local function colorOf(current: room.Room): string
  if current.problem then
    return "error"
  elseif current.work then
    return "secondary"
  end

  return if current.state == "on" then "primary" else "on_surface_variant/0.5"
end

local function isShown(current: room.Room): boolean
  return noctalia.getConfig("always_show") ~= false
    or current.state == "on"
    or current.work ~= nil
    or current.problem ~= nil
end

local function draw()
  local current = client.room() or room.empty("starting")
  local people = current.people or {}
  local rows: { TooltipRow } = { { key = "Neko", value = text.state(current) } }
  local glyph = noctalia.getConfig("glyph")
  local children = {
    ui.glyph({
      key = "icon",
      name = if type(glyph) == "string" and glyph ~= "" then glyph else "cat",
      size = ICON,
      color = colorOf(current),
    }),
  }

  if current.state == "on" then
    table.insert(rows, { key = noctalia.tr("browser"), value = text.image(current.image) })
    table.insert(rows, { key = noctalia.tr("people.title"), value = tostring(#people) })

    if noctalia.getConfig("show_browser") == true then
      table.insert(children, label.value(text.image(current.image), { key = "browser" }))
    end
  end

  if #people > 0 and noctalia.getConfig("show_count") ~= false then
    table.insert(children, label.value(tostring(#people), { key = "count", fontWeight = "semibold" }))
  end

  barWidget.render(ui.row({ key = "status", gap = GAP, align = "center" }, children))
  barWidget.setTooltip(rows)
  barWidget.setVisible(isShown(current))
end

function update() end

function onConfigChanged()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

noctalia.setUpdateInterval(RESTING_MS)
mirror.watch(keys.ROOM, draw)
draw()
