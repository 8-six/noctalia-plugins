--!strict
-- [[widget]] An icon while the system wants something, and nothing in the bar otherwise. A click opens
-- the panel.

local client = require("./lib/client.luau")
local flatpak = require("./lib/flatpak.luau")
local keys = require("./lib/keys.luau")
local snapshot = require("./lib/snapshot.luau")
local text = require("./ui/text.luau")

local QUIET: { [snapshot.Phase]: boolean? } = { unsupported = true, unknown = true, current = true }

-- nil when there is nothing to say about them.
local function appsToShow(): flatpak.Apps?
  local apps = if noctalia.getConfig("show_apps") ~= false then client.apps() else nil

  return if apps and #apps.list > 0 then apps else nil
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
  local look = text.look(phase)
  local isAboutApps = not isBusy and apps ~= nil
  local tooltip = `{noctalia.tr("title")} · {text.title(phase)}`

  if apps then
    tooltip ..= `\n{noctalia.tr("apps.title")} · {text.apps(apps)}`
  end

  barWidget.render(ui.glyph({
    key = if isAboutApps then "apps" else phase,
    name = if isAboutApps then "download" else look.glyph,
    color = if isAboutApps then "primary" else look.color,
  }))
  barWidget.setTooltip(tooltip)
end

function onClick()
  client.openPanel()
end

noctalia.state.watch(keys.SNAPSHOT, draw)
noctalia.state.watch(keys.APPS, draw)
draw()
