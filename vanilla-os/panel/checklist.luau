--!strict
-- A line with a box for each update: the system, the Flatpak apps and the containers.

local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local motion = require("./motion.luau")
local selection = require("../lib/selection.luau")
local snapshot = require("../lib/snapshot.luau")
local spinner = require("./spinner.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")

export type Data = { current: snapshot.Snapshot, apps: flatpak.Apps?, containers: { container.Container } }

export type Row = {
  id: string,
  icon: UiNode,
  name: string,
  value: string,
  valueColor: string?,
  valueWidth: number,
  tooltip: string?,
  isUpdating: boolean,
  canCheck: boolean,
}

local GAP = style.GAP
local ROW, BOX, BOX_RADIUS, CHECK = 30, 20, 5, 14
local ICON, GLYPH = 20, 18
local SIZE_WIDTH, STATE_WIDTH = 60, 150 -- of "148.0 MB" and of what became of a container

local WAITING = 0.45 -- the opacity of a box that has to wait for the updates under way

local M = { PITCH = ROW + GAP.icon }

local function glyph(name: string, color: string?): UiNode
  return ui.row({ key = "icon", width = ICON, justify = "center" }, {
    ui.glyph({ key = "glyph", name = name, size = GLYPH, color = color or "on_surface_variant" }),
  })
end

local function appIcon(path: string?): UiNode
  return if path and path ~= ""
    then ui.image({ key = "icon", path = path, width = ICON, height = ICON, fit = "contain" })
    else glyph("package")
end

local function systemRow(current: snapshot.Snapshot): Row
  local version = current.version

  return {
    id = selection.SYSTEM,
    icon = glyph("versions", style.color("primary")),
    name = noctalia.tr("system.title"),
    value = if version then `{version.root} → {snapshot.otherRoot(version)}` else "",
    valueColor = style.color("primary"),
    valueWidth = SIZE_WIDTH,
    isUpdating = false,
    canCheck = true,
  }
end

local function appRow(app: flatpak.Application, updating: { string }?): Row
  return {
    id = app.ref,
    icon = appIcon(app.icon),
    name = app.name,
    value = app.size,
    valueWidth = SIZE_WIDTH,
    isUpdating = updating ~= nil and table.find(updating, app.ref) ~= nil,
    canCheck = updating == nil,
  }
end

local function containerRow(current: container.Container): Row
  local hasFailed = current.result == "failed" and not current.isUpdating
  local subsystem = current.subsystem

  return {
    id = current.id,
    icon = glyph(if subsystem then "stack-2" else "terminal-2", if hasFailed then "error" else nil),
    name = if subsystem then subsystem.name else noctalia.tr("container.title"),
    value = text.container(current),
    valueColor = if hasFailed then "error" else nil,
    valueWidth = STATE_WIDTH,
    tooltip = text.containerDetail(current),
    isUpdating = current.isUpdating,
    canCheck = not current.isUpdating,
  }
end

function M.apps(apps: flatpak.Apps?): { Row }
  local list: { Row } = {}

  if apps then
    for i, app in apps.list do
      list[i] = appRow(app, apps.updating)
    end
  end

  return list
end

function M.containers(containers: { container.Container }): { Row }
  local list: { Row } = {}

  for i, current in containers do
    list[i] = containerRow(current)
  end

  return list
end

function M.rows(data: Data): { Row }
  local list = if selection.hasSystem(data.current.phase) then { systemRow(data.current) } else {}
  local apps, containers = M.apps(data.apps), M.containers(data.containers)
  table.move(apps, 1, #apps, #list + 1, list)
  table.move(containers, 1, #containers, #list + 1, list)

  return list
end

-- `isPartial` when only some of what it stands for is checked.
function M.box(isChecked: boolean, canCheck: boolean, isPartial: boolean?): UiNode
  local color = style.color("primary")
  local children = if isChecked
    then { ui.glyph({ name = if isPartial then "minus" else "check", size = CHECK, color = style.on(color) }) }
    else {}

  return ui.column({
    key = "box",
    width = BOX,
    height = BOX,
    radius = style.softened(BOX_RADIUS),
    fill = if isChecked then color else `{color}/0`,
    border = if isChecked then color else "on_surface_variant/0.7",
    align = "center",
    justify = "center",
    opacity = if canCheck then 1 else WAITING,
  }, children)
end

local function draw(
  row: Row,
  choices: selection.Choices,
  state: motion.Motion,
  width: number,
  onCheck: (string, boolean) -> ()
): UiNode
  local isChecked = selection.isChecked(choices, row.id)
  -- With large text the state of a container leaves no room for its name.
  local hasValue = row.value ~= "" and not (row.valueWidth == STATE_WIDTH and style.isTextLarge())
  local taken = if hasValue then style.text(row.valueWidth) + GAP.block else 0
  local children = {
    if row.isUpdating then spinner.draw(state, BOX) else M.box(isChecked, row.canCheck),
    row.icon,
    label.value(row.name, {
      key = "name",
      flexGrow = 1,
      maxWidth = width - BOX - ICON - 2 * GAP.block - taken,
    }),
  }

  if hasValue then
    table.insert(children, label.quiet(row.value, { key = "value", color = row.valueColor }))
  end

  local node = ui.row({
    key = row.id,
    width = width,
    height = ROW,
    radius = style.softened(BOX_RADIUS),
    gap = GAP.block,
    align = "center",
    tooltip = row.tooltip,
    onClick = if row.canCheck
      then function()
        onCheck(row.id, not isChecked)
      end
      else nil,
  }, children)

  return if row.canCheck then lit.on(row.id, node) else node
end

function M.count(data: Data): number
  local system = if selection.hasSystem(data.current.phase) then 1 else 0

  return system + (if data.apps then #data.apps.list else 0) + #data.containers
end

-- What a list as wide as `width` has for its rows while it scrolls.
function M.insideScroll(width: number): number
  return width - tokens.SCROLL_GUTTER
end

-- Rows of one height, which scroll when there are more than `maxRows`.
function M.scrolling(children: { UiNode }, width: number, rowHeight: number, maxRows: number): UiNode
  if #children <= maxRows then
    return ui.column({ key = "rows", gap = GAP.icon, align = "start" }, children)
  end

  -- Half a row more shows that there is something below. The scroll keeps a margin of its own, so it starts further left
  -- and higher to line up with the title and with a list that does not scroll.
  local inset, insetTop = tokens.SCROLL_INSET.x, tokens.SCROLL_INSET.y
  local height = (rowHeight + GAP.icon) * maxRows + rowHeight / 2

  return ui.column({
    key = "view",
    width = width + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.column({ key = "frame", height = height + insetTop, align = "stretch", translateY = -insetTop }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = GAP.icon }, children),
    }),
  })
end

function M.draw(
  list: { Row },
  choices: selection.Choices,
  state: motion.Motion,
  width: number,
  maxRows: number,
  onCheck: (string, boolean) -> ()
): UiNode
  local isScrolling = #list > maxRows
  local room = if isScrolling then M.insideScroll(width) else width
  local children: { UiNode } = {}

  for i, row in list do
    children[i] = draw(row, choices, state, room, onCheck)
  end

  return M.scrolling(children, width, ROW, maxRows)
end

return table.freeze(M)
