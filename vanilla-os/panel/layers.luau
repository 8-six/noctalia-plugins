--!strict
-- Design "layers": one line for each area, always the same three, that opens to choose what is in it. The system tells
-- in its own line how its update goes.

local areas = require("./areas.luau")
local checklist = require("./checklist.luau")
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

type Line = {
  key: string,
  glyph: string,
  color: string?,
  name: string,
  detail: string,
  detailColor: string?,
  ids: { string },
  isUpdating: boolean,
  ending: UiNode?,
  endingWidth: number,
  onClick: (() -> ())?,
}

local GAP = style.GAP
local BOX, GLYPH, CHEVRON = 20, 20, 16
local LINE, RADIUS = 44, 8
local BAR = 6
local INDENT = BOX + GAP.block -- of what is in an area
local OPEN_ROWS = 5
local VERSION_WIDTH = 90 -- of "2 min 14 s" and of "A → B"

local M = {}

local function box(line: Line, view: areas.View): UiNode
  local checked = #selection.checked(line.ids, view.choices)
  local isFull = checked == #line.ids

  if line.isUpdating then
    return spinner.draw(view.state, BOX)
  elseif #line.ids == 0 then
    return ui.box({ key = "nothing", width = BOX, height = BOX })
  end

  local node = checklist.box(checked > 0, true, not isFull)

  node.props.onClick = function()
    view.handlers.choose(line.ids, not isFull)
  end

  return node
end

local function draw(line: Line, view: areas.View, width: number): UiNode
  local taken = BOX + GLYPH + 2 * GAP.block + (if line.ending then line.endingWidth + GAP.block else 0)
  local room = width - taken
  local children = {
    box(line, view),
    ui.glyph({ key = "glyph", name = line.glyph, size = GLYPH, color = line.color or "on_surface_variant" }),
    ui.column({ key = "words", width = room, gap = GAP.mark, justify = "center" }, {
      label.value(line.name, { key = "name", fontWeight = "semibold", maxWidth = room }),
      label.quiet(line.detail, { key = "detail", color = line.detailColor, maxWidth = room }),
    }),
  }

  if line.ending then
    table.insert(children, line.ending)
  end

  local node = ui.row({
    key = line.key,
    width = width,
    minHeight = style.text(LINE),
    gap = GAP.block,
    align = "center",
    radius = style.softened(RADIUS),
    onClick = line.onClick,
  }, children)

  return if line.onClick then lit.on(line.key, node) else node
end

local function system(view: areas.View, width: number): { UiNode }
  local current = view.data.current
  local version, look = current.version, text.look(current.phase)
  local color = style.color(look.color)
  local isRunning = snapshot.isBusy(current.phase)
  local hasUpdate = selection.hasSystem(current.phase)
  local ending = if hasUpdate and version
    then `{version.root} → {snapshot.otherRoot(version)}`
    else text.time(current)

  local nodes = {
    draw({
      key = "system",
      glyph = "versions",
      color = color,
      name = noctalia.tr("system.title"),
      detail = text.title(current.phase),
      detailColor = if current.phase == "failed" then "error" else nil,
      ids = if hasUpdate then { selection.SYSTEM } else {},
      isUpdating = isRunning,
      ending = if ending
        then label.cell(style.text(VERSION_WIDTH), "end", label.quiet(ending, { key = "ending", color = color }))
        else nil,
      endingWidth = style.text(VERSION_WIDTH),
    }, view, width),
  }

  if isRunning and style.motionSpeed() > 0 then
    table.insert(nodes, meter.running(motion.sweep(view.state), color, width, BAR))
  end

  table.insert(nodes, areas.systemButton(view) :: any)

  return nodes
end

local function area(found: areas.Area?, view: areas.View, width: number): { UiNode }
  if found == nil then
    return {}
  end

  local isOpen = view.opened == found.id and #found.rows > 0
  local isUpdating = #found.rows > 0 and #found.ids == 0
  local nodes = {
    draw({
      key = found.id,
      glyph = found.glyph,
      name = found.name,
      detail = found.detail,
      detailColor = if found.hasFailed then "error" else nil,
      ids = found.ids,
      isUpdating = isUpdating,
      ending = if #found.rows > 0
        then ui.glyph({
          key = "chevron",
          name = if isOpen then "chevron-up" else "chevron-down",
          size = CHEVRON,
          color = "on_surface_variant",
        })
        else nil,
      endingWidth = CHEVRON,
      onClick = if #found.rows > 0
        then function()
          view.handlers.open(found.id)
        end
        else nil,
    }, view, width),
  }

  if isOpen then
    local function onCheck(id: string, isChecked: boolean)
      view.handlers.choose({ id }, isChecked)
    end

    table.insert(
      nodes,
      ui.row({ key = `{found.id}:rows` }, {
        ui.box({ key = "indent", width = INDENT, height = 1 }),
        checklist.draw(found.rows, view.choices, view.state, width - INDENT, OPEN_ROWS, onCheck),
      })
    )
  end

  return nodes
end

function M.draw(view: areas.View): UiNode
  local data = view.data
  local width = style.inside(view.width)
  local ids = selection.ids(data.current.phase, data.apps, data.containers)
  local children = {
    title.draw(
      updates.heading(data),
      if #ids > 1 then { updates.all(ids, view.choices, view.handlers.choose) } else nil
    ),
  }

  local groups = {
    system(view, width),
    area(areas.apps(data), view, width),
    area(areas.containers(data), view, width),
  }

  for i, nodes in groups do
    if i > 1 and #nodes > 0 then
      table.insert(children, ui.separator({ key = `line:{i}` }))
    end

    table.move(nodes, 1, #nodes, #children + 1, children)
  end

  table.insert(children, areas.main(view) :: any)

  return style.card({ key = "layers" }, children)
end

return table.freeze(M)
