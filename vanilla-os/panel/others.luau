--!strict
-- The card of the apps and the subsystems: a line for each that opens to choose what is in it.

local areas = require("./areas.luau")
local checklist = require("./checklist.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local lit = require("../shared/lit.luau")
local selection = require("../lib/selection.luau")
local spinner = require("./spinner.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")

local GAP = style.GAP
local BOX, CHEVRON = 20, 16
local LINE, RADIUS = 44, 8
local INDENT = BOX + GAP.block -- of what is in an area
local OPEN_ROWS = 5

local LINK = 96 -- what the words at the end of the title take

local M = {}

local function box(found: areas.Area, view: areas.View): UiNode
  local checked = #selection.checked(found.ids, view.choices)
  local isFull = checked == #found.ids

  if #found.rows == 0 then
    return ui.box({ key = "nothing", width = BOX, height = BOX })
  elseif #found.ids == 0 then
    return spinner.draw(view.state, BOX)
  end

  local node = checklist.box(checked > 0, true, not isFull)

  node.props.onClick = function()
    view.handlers.choose(found.ids, not isFull)
  end

  return node
end

local function line(found: areas.Area, view: areas.View, width: number, isOpen: boolean): UiNode
  local canOpen = #found.rows > 0
  local log = found.log
  local room = width - BOX - GAP.block
  room -= if log then style.CONTROL.sm + GAP.block else 0
  room -= if canOpen then CHEVRON + GAP.block else 0

  local children = {
    box(found, view),
    ui.column({ key = "words", width = room, gap = GAP.mark, justify = "center" }, {
      label.value(found.name, { key = "name", fontWeight = "semibold", maxWidth = room }),
      label.quiet(found.detail, {
        key = "detail",
        color = if found.hasFailed then "error" else nil,
        maxWidth = room,
      }),
    }),
  }

  if log then
    table.insert(
      children,
      header.button("log", "file-text", noctalia.tr("log.show"), function()
        view.handlers.log(log)
      end)
    )
  end

  if canOpen then
    local chevron = if isOpen then "chevron-up" else "chevron-down"
    table.insert(children, ui.glyph({ key = "chevron", name = chevron, size = CHEVRON, color = "on_surface_variant" }))
  end

  local node = ui.row({
    key = found.id,
    width = width,
    minHeight = style.text(LINE),
    gap = GAP.block,
    align = "center",
    radius = style.softened(RADIUS),
    onClick = if canOpen
      then function()
        view.handlers.open(found.id)
      end
      else nil,
  }, children)

  return if canOpen then lit.on(found.id, node) else node
end

local function area(found: areas.Area, view: areas.View, width: number): { UiNode }
  local isOpen = view.opened == found.id and #found.rows > 0
  local nodes = { line(found, view, width, isOpen) }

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

-- nil on a computer without either.
function M.draw(view: areas.View): UiNode?
  local data = view.data
  local width = style.inside(view.width)
  local list: { areas.Area } = {}
  table.insert(list, areas.apps(data, view.told) :: any)
  table.insert(list, areas.containers(data, view.told) :: any)

  if #list == 0 then
    return nil
  end

  local ids = selection.ids("current", data.apps, data.containers)
  local isAll = #selection.checked(ids, view.choices) == #ids
  local all = if #ids > 1
    then {
      link.draw("all", noctalia.tr(if isAll then "updates.uncheck_all" else "updates.check_all"), function()
        view.handlers.choose(ids, not isAll)
      end, style.color("primary")),
    }
    else nil
  local words = noctalia.tr(if #list > 1 then "areas.others" else `areas.{list[1].id}`)
  local children = { title.draw(words, all, if all then width - style.text(LINK) else nil) }

  for i, found in list do
    if i > 1 then
      table.insert(children, ui.separator({ key = `line{i}` }))
    end

    local nodes = area(found, view, width)
    table.move(nodes, 1, #nodes, #children + 1, children)
  end

  table.insert(children, areas.button(view) :: any)

  return style.card({ key = "others" }, children)
end

return table.freeze(M)
