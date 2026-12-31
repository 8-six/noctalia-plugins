--!strict
-- Design "mosaic": a tile for the system, one for all the apps and one for each subsystem. A click on a tile checks it,
-- and the one button updates what is checked.

local areas = require("./areas.luau")
local checklist = require("./checklist.luau")
local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local selection = require("../lib/selection.luau")
local snapshot = require("../lib/snapshot.luau")
local spinner = require("./spinner.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local updates = require("./updates.luau")

type Tile = {
  key: string,
  mark: UiNode,
  name: string,
  detail: string,
  detailColor: string?,
  ids: { string },
  isUpdating: boolean,
  tooltip: string?,
  below: UiNode?,
}

local GAP = style.GAP
local PADDING, RADIUS = 10, 9
local MARK, MARK_RADIUS = 32, 8
local BADGE = 16
local TILE = 54 -- the height of one without anything below
local COLUMNS, OPEN_ROWS = 2, 4
local APP_ICON, MAX_ICONS = 26, 9
local LEFT_OUT = 0.35 -- the opacity of an app that is not checked
local BAR = 6

local M = {}

local function mark(glyph: string, color: string): UiNode
  return ui.column({
    key = "mark",
    width = MARK,
    height = MARK,
    radius = style.softened(MARK_RADIUS),
    fill = `{color}/0.14`,
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = glyph, size = 18, color = color }) })
end

-- The first letter, for what has no icon.
local function letter(name: string, size: number, color: string): UiNode
  local first = utf8.offset(name, 2)

  return ui.column({
    key = "mark",
    width = size,
    height = size,
    radius = style.softened(MARK_RADIUS),
    fill = `{color}/0.14`,
    align = "center",
    justify = "center",
  }, {
    label.value(string.upper(if first then string.sub(name, 1, first - 1) else name), {
      fontWeight = "bold",
      color = color,
    }),
  })
end

local function badge(tile: Tile, checked: number, view: areas.View): UiNode
  if tile.isUpdating then
    return spinner.draw(view.state, BADGE)
  end

  return ui.glyph({
    key = "badge",
    name = if checked == 0 then "circle" elseif checked < #tile.ids then "circle-minus" else "circle-check-filled",
    size = BADGE,
    color = if checked > 0 then style.color("primary") else "on_surface_variant/0.5",
    visible = #tile.ids > 0,
  })
end

local function draw(tile: Tile, view: areas.View, width: number): UiNode
  local checked = #selection.checked(tile.ids, view.choices)
  local isChecked = checked > 0 and checked == #tile.ids
  local color = style.color("primary")
  local room = width - 2 * PADDING - MARK - BADGE - 2 * GAP.block
  local children = {
    ui.row({ key = "head", gap = GAP.block, align = "center" }, {
      tile.mark,
      ui.column({ key = "words", width = room, gap = GAP.mark }, {
        label.value(tile.name, { key = "name", fontWeight = "semibold", maxWidth = room }),
        label.quiet(tile.detail, { key = "detail", color = tile.detailColor, maxWidth = room }),
      }),
      badge(tile, checked, view),
    }),
  }

  table.insert(children, tile.below :: any)

  local node = ui.column({
    key = tile.key,
    width = width,
    minHeight = style.text(TILE),
    padding = PADDING,
    gap = GAP.block,
    justify = "center",
    radius = style.softened(RADIUS),
    fill = if isChecked then `{color}/0.1` else "on_surface/0.04",
    border = if isChecked then `{color}/0.7` else "outline_variant/0",
    tooltip = tile.tooltip,
    onClick = if #tile.ids > 0
      then function()
        view.handlers.choose(tile.ids, not isChecked)
      end
      else nil,
  }, children)

  return if #tile.ids > 0 then lit.on(tile.key, node) else node
end

local function system(view: areas.View, width: number): UiNode
  local current = view.data.current
  local version, look = current.version, text.look(current.phase)
  local color = style.color(look.color)
  local isRunning = snapshot.isBusy(current.phase)
  local detail, time = text.title(current.phase), text.time(current)

  if selection.hasSystem(current.phase) and version then
    detail = `{detail} · {version.root} → {snapshot.otherRoot(version)}`
  elseif time then
    detail = `{detail} · {time}`
  end

  local below: { UiNode } = {}

  if isRunning and style.motionSpeed() > 0 then
    table.insert(below, meter.running(motion.sweep(view.state), color, width - 2 * PADDING, BAR))
  end

  table.insert(below, areas.systemButton(view) :: any)

  return draw({
    key = "system",
    mark = mark("versions", color),
    name = noctalia.tr("system.title"),
    detail = detail,
    detailColor = if current.phase == "failed" then "error" else nil,
    ids = if selection.hasSystem(current.phase) then { selection.SYSTEM } else {},
    isUpdating = isRunning,
    below = if #below > 0 then ui.column({ key = "below", gap = GAP.block, align = "stretch" }, below) else nil,
  }, view, width)
end

-- A click on an app leaves it out, or takes it back.
local function appIcon(app: flatpak.Application, view: areas.View, canCheck: boolean): UiNode
  local isChecked = selection.isChecked(view.choices, app.ref)

  return ui.column({
    key = app.ref,
    opacity = if isChecked then 1 else LEFT_OUT,
    tooltip = if app.size ~= "" then `{app.name} · {app.size}` else app.name,
    onClick = if canCheck
      then function()
        view.handlers.choose({ app.ref }, not isChecked)
      end
      else nil,
  }, {
    if app.icon and app.icon ~= ""
      then ui.image({ key = "icon", path = app.icon, width = APP_ICON, height = APP_ICON, fit = "contain" })
      else letter(app.name, APP_ICON, "on_surface"),
  })
end

local function icons(list: { flatpak.Application }, view: areas.View, canCheck: boolean): UiNode?
  local children: { UiNode } = {}

  for i = 1, math.min(#list, MAX_ICONS) do
    children[i] = appIcon(list[i], view, canCheck)
  end

  if #list > MAX_ICONS then
    table.insert(children, label.quiet(`+{#list - MAX_ICONS}`, { key = "more" }))
  end

  return if #children > 0 then ui.row({ key = "icons", gap = GAP.icon, align = "center" }, children) else nil
end

local function apps(view: areas.View, width: number): UiNode?
  local found = areas.apps(view.data)

  if found == nil then
    return nil
  end

  return draw({
    key = "apps",
    mark = mark("apps", "on_surface_variant"),
    name = found.name,
    detail = found.detail,
    detailColor = if found.hasFailed then "error" else nil,
    ids = found.ids,
    isUpdating = #found.rows > 0 and #found.ids == 0,
    below = icons(if view.data.apps then view.data.apps.list else {}, view, #found.ids > 0),
  }, view, width)
end

local function subsystem(current: container.Container, view: areas.View, width: number): UiNode
  local known = current.subsystem
  local hasFailed = areas.hasFailed(current)
  local color = if hasFailed then "error" else "on_surface_variant"
  local state = text.container(current) -- too long for half the width once it has ended
  local detail = if known then known.manager else "vso"

  if current.isUpdating then
    detail = state
  elseif current.result then
    detail = noctalia.tr(`areas.tile.{current.result}`)
  end

  local name = if known then known.name else "apt"

  return draw({
    key = current.id,
    mark = if known then letter(name, MARK, color) else mark("terminal-2", color),
    name = name,
    detail = detail,
    detailColor = if hasFailed then "error" else nil,
    ids = if current.isUpdating then {} else { current.id },
    isUpdating = current.isUpdating,
    tooltip = if state == "" then text.containerDetail(current) else `{text.containerDetail(current)} · {state}`,
  }, view, width)
end

local function subsystems(view: areas.View, width: number): UiNode?
  local list = view.data.containers

  if #list == 0 then
    return nil
  end

  local isLong = math.ceil(#list / COLUMNS) > OPEN_ROWS
  local room = if isLong then checklist.insideScroll(width) else width
  local part = (room - GAP.icon) / COLUMNS
  local rows: { UiNode } = {}

  for first = 1, #list, COLUMNS do
    local tiles: { UiNode } = {}

    for i = first, math.min(first + COLUMNS - 1, #list) do
      table.insert(tiles, subsystem(list[i], view, part))
    end

    table.insert(rows, ui.row({ key = `row:{first}`, gap = GAP.icon }, tiles))
  end

  return checklist.scrolling(rows, width, style.text(TILE), OPEN_ROWS)
end

function M.draw(view: areas.View): UiNode
  local data = view.data
  local width = style.inside(view.width)
  local ids = selection.ids(data.current.phase, data.apps, data.containers)
  local tiles = { system(view, width) }
  table.insert(tiles, apps(view, width) :: any)
  table.insert(tiles, subsystems(view, width) :: any)

  local children = {
    title.draw(
      updates.heading(data),
      if #ids > 1 then { updates.all(ids, view.choices, view.handlers.choose) } else nil
    ),
    ui.column({ key = "tiles", gap = GAP.icon, align = "stretch" }, tiles),
  }

  table.insert(children, areas.main(view) :: any)

  return style.card({ key = "mosaic" }, children)
end

return table.freeze(M)
