--!strict
-- [[widget]] An icon, with the number of updates or a dot, while the system wants something, and nothing in the bar
-- otherwise. A click opens the panel.

local client = require("./lib/client.luau")
local flatpak = require("./lib/flatpak.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local mirror = require("./shared/mirror.luau")
local snapshot = require("./lib/snapshot.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local QUIET: { [snapshot.Phase]: boolean? } = { unsupported = true, unknown = true, current = true }

local ICON = 15 -- as in the Monitor widget
local DOT_ICON, DOT_ROW, DOT, DOT_BORDER = 17, 20, 8, 1
local DOT_X, DOT_Y = -7, -6 -- from after the icon to its upper corner
local TRACK_WIDTH, TRACK_HEIGHT, DASH = 16, 2, 8
local TRACK_Y = 1 -- lower, so that the icon stays near the middle of the bar
local RUN_MS = 1400 -- once along the track
local FRAME_MS, RESTING_MS = 33, 1000

type Content = { phase: snapshot.Phase, glyph: string, color: string, count: number, isRunning: boolean }

local isAnimating = false
local shown: Content? = nil -- what the bar has, drawn again while its track runs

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

-- The dash that runs under the icon. It comes in at one end and goes out at the other, and stays in the middle when the
-- shell does not move.
local function track(color: string): UiNode
  local passed = noctalia.nowMs() * style.motionSpeed() % RUN_MS / RUN_MS
  local position = if style.motionSpeed() > 0 then passed * (TRACK_WIDTH + DASH) - DASH else (TRACK_WIDTH - DASH) / 2
  local radius = style.round(TRACK_HEIGHT)

  return ui.row({
    key = "track",
    width = TRACK_WIDTH,
    height = TRACK_HEIGHT,
    radius = radius,
    fill = style.TRACK,
    clip = true,
  }, {
    ui.box({ width = DASH, height = TRACK_HEIGHT, radius = radius, fill = color, translateX = position }),
  })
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
        fill = content.color,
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
  local node = if isDotted
    then dotted(content)
    else ui.glyph({ key = content.glyph, name = content.glyph, size = ICON, color = content.color })

  if not content.isRunning then
    return node
  end

  return ui.column({ key = "running", gap = style.GAP.mark, align = "center", translateY = TRACK_Y }, {
    node,
    track(content.color),
  })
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

local function animate(isMoving: boolean)
  if isMoving ~= isAnimating then
    isAnimating = isMoving
    noctalia.setUpdateInterval(if isMoving then FRAME_MS else RESTING_MS)
  end
end

local function draw()
  local current = client.snapshot()
  local apps = appsToShow()
  local phase: snapshot.Phase = if current then current.phase else "unknown"
  local isShown = QUIET[phase] == nil or apps ~= nil or noctalia.getConfig("always_show") == true
  barWidget.setVisible(isShown)

  if not isShown then
    shown = nil
    animate(false)
    return
  end

  local rows: { TooltipRow } = { { key = noctalia.tr("system.title"), value = text.title(phase) } }

  if apps then
    table.insert(rows, { key = noctalia.tr("apps.title"), value = text.apps(apps) })
  end

  local content = describe(phase, apps)
  shown = content
  animate(content.isRunning and style.motionSpeed() > 0)
  render(content)
  barWidget.setTooltip(rows)
end

function update()
  if isAnimating and shown then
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

noctalia.setUpdateInterval(RESTING_MS)
style.follow()
mirror.watch(keys.SNAPSHOT, draw)
mirror.watch(keys.APPS, draw)
draw()
