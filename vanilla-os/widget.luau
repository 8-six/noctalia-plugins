--!strict
-- [[widget]] An icon, with the number of updates or a dot, while the system wants something, and nothing in the bar
-- otherwise. It blinks while an update runs. A click opens the panel.

local client = require("./lib/client.luau")
local flatpak = require("./lib/flatpak.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local mirror = require("./shared/mirror.luau")
local pulse = require("./shared/pulse.luau")
local snapshot = require("./lib/snapshot.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local QUIET: { [snapshot.Phase]: boolean? } = { unsupported = true, unknown = true, current = true }

local ICON = 15 -- as in the Monitor widget
local DOT_ICON, DOT_ROW, DOT, DOT_BORDER = 17, 20, 8, 1
local DOT_X, DOT_Y = -7, -6 -- from after the icon to its upper corner
local RESTING_MS = 60000

type Content = { phase: snapshot.Phase, glyph: string, color: string, count: number, isRunning: boolean }

local blink = pulse.new(RESTING_MS)
local shown: Content? = nil -- what the bar has, drawn again while it blinks

-- nil when there is nothing to say about them.
local function appsToShow(): flatpak.Apps?
  local apps = if noctalia.getConfig("show_apps") ~= false then client.apps() else nil

  return if apps and #apps.list > 0 then apps else nil
end

-- The number is of what can be updated now, so there is none while an update runs or waits for the restart.
local function describe(phase: snapshot.Phase, apps: flatpak.Apps?): Content
  local look = text.look(phase)
  local appCount = if apps then #apps.list else 0
  local isAboutApps = QUIET[phase] == true and appCount > 0
  local isUpdatingApps = isAboutApps and apps ~= nil and apps.updating ~= nil
  local count = 0

  if phase == "available" then
    count = appCount + 1
  elseif isAboutApps and not isUpdatingApps then
    count = appCount
  end

  return {
    phase = phase,
    glyph = if isAboutApps then "download" else look.glyph,
    color = style.color(if isAboutApps then "primary" else look.color),
    count = count,
    isRunning = snapshot.isBusy(phase) or isUpdatingApps,
  }
end

local function dotted(content: Content): UiNode
  local children = {
    ui.glyph({ key = "glyph", name = "versions", size = DOT_ICON, color = "on_surface" }),
  }

  -- What is quiet is only there because the icon always is.
  if content.color ~= "on_surface_variant" then
    table.insert(
      children,
      ui.box({
        key = "dot",
        width = DOT,
        height = DOT,
        radius = style.round(DOT),
        fill = pulse.color(blink, content.color),
        border = "surface",
        borderWidth = DOT_BORDER,
        translateX = DOT_X,
        translateY = DOT_Y,
      })
    )
  end

  return ui.row({ key = "dotted", width = DOT_ROW, align = "center", justify = "center" }, children)
end

local function icon(content: Content, isDotted: boolean): UiNode
  return if isDotted then dotted(content) else pulse.glyph(blink, content.glyph, ICON, content.color)
end

local function render(content: Content)
  local isDotted = noctalia.getConfig("design") == "dot"
  local isVertical = barWidget.isVertical()
  local children = { icon(content, isDotted) }

  if not isDotted and content.count > 0 and noctalia.getConfig("show_count") ~= false then
    table.insert(
      children,
      label.value(tostring(content.count), {
        key = "count",
        fontSize = if isVertical then style.TYPE.mini else nil,
        fontWeight = "medium",
      })
    )
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isVertical then ui.column else ui.row
  barWidget.render(box({ key = "status", gap = style.GAP.icon, align = "center" }, children))
end

local function draw()
  local current = client.snapshot()
  local apps = appsToShow()
  local phase: snapshot.Phase = if current then current.phase else "unknown"
  local isShown = QUIET[phase] == nil or apps ~= nil or noctalia.getConfig("always_show") == true
  barWidget.setVisible(isShown)

  if not isShown then
    shown = nil
    pulse.set(blink, false)
    return
  end

  local rows: { TooltipRow } = { { key = noctalia.tr("system.title"), value = text.title(phase) } }

  if apps then
    table.insert(rows, { key = noctalia.tr("apps.title"), value = text.apps(apps) })
  end

  local content = describe(phase, apps)
  shown = content
  pulse.set(blink, content.isRunning)
  render(content)
  barWidget.setTooltip(rows)
end

function update()
  if shown and pulse.isMoving(blink) then
    render(shown)
  end
end

function onConfigChanged()
  style.follow()
  draw()
end

function onClick()
  client.openPanel()
end

style.follow()
mirror.watch(keys.SNAPSHOT, draw)
mirror.watch(keys.APPS, draw)
draw()
