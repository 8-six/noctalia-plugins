--!strict
-- [[widget]] An icon with the number of updates while the system wants something, and nothing in the bar otherwise. A
-- click opens the panel.

local client = require("./lib/client.luau")
local flatpak = require("./lib/flatpak.luau")
local keys = require("./lib/keys.luau")
local label = require("./ui/label.luau")
local snapshot = require("./lib/snapshot.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local QUIET: { [snapshot.Phase]: boolean? } = { unsupported = true, unknown = true, current = true }

local ICON = 15 -- as in the Monitor widget

-- nil when there is nothing to say about them.
local function appsToShow(): flatpak.Apps?
  local apps = if noctalia.getConfig("show_apps") ~= false then client.apps() else nil

  return if apps and #apps.list > 0 then apps else nil
end

local function updateCount(phase: snapshot.Phase, apps: flatpak.Apps?): number
  return (if apps then #apps.list else 0) + (if phase == "available" then 1 else 0)
end

local function content(phase: snapshot.Phase, isAboutApps: boolean, count: number): UiNode
  local look = text.look(phase)
  local children = {
    ui.glyph({
      key = if isAboutApps then "apps" else phase,
      name = if isAboutApps then "download" else look.glyph,
      size = ICON,
      color = style.color(if isAboutApps then "primary" else look.color),
    }),
  }

  if count > 0 and noctalia.getConfig("show_count") ~= false then
    local isVertical = barWidget.isVertical()
    table.insert(
      children,
      label.value(tostring(count), {
        key = "count",
        fontSize = if isVertical then style.TYPE.mini else nil,
        fontWeight = "medium",
      })
    )
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if barWidget.isVertical() then ui.column else ui.row

  return box({ key = "status", gap = style.GAP.icon, align = "center" }, children)
end

local function draw()
  local current = client.snapshot()
  local apps = appsToShow()
  local isBusy = current ~= nil and QUIET[current.phase] == nil
  local isShown = isBusy or apps ~= nil or noctalia.getConfig("always_show") == true
  barWidget.setVisible(isShown)

  if not isShown then
    return
  end

  local phase: snapshot.Phase = if current then current.phase else "unknown"
  local isAboutApps = not isBusy and apps ~= nil
  local rows: { TooltipRow } = { { key = noctalia.tr("system.title"), value = text.title(phase) } }

  if apps then
    table.insert(rows, { key = noctalia.tr("apps.title"), value = text.apps(apps) })
  end

  barWidget.render(content(phase, isAboutApps, updateCount(phase, apps)))
  barWidget.setTooltip(rows)
end

function onClick()
  client.openPanel()
end

style.follow()
noctalia.state.watch(keys.SNAPSHOT, draw)
noctalia.state.watch(keys.APPS, draw)
draw()
