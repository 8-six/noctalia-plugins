--!strict
-- Design "slots": the two partitions of the system side by side, with the way the update goes, and the apps and the
-- subsystems below, each with a button of its own. There is nothing to check: what has a button can be updated alone.

local actions = require("../lib/actions.luau")
local areas = require("./areas.luau")
local checklist = require("./checklist.luau")
local header = require("./header.luau")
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

local GAP = style.GAP
local ARROW, SLOT, SLOT_PADDING, SLOT_RADIUS = 20, 92, 10, 9
local BAR = 6
local BELOW = 17 -- the height of a line of quiet text
local GLYPH, CHEVRON = 20, 14
local LINE, ROW, RADIUS = 44, 32, 8
local BUTTON_WIDTH = 104 -- of "Atualizar", the longest translation, with its icon
local STATE_WIDTH = 130
local OPEN_ROWS = 5
local ROOTS = { "A", "B" }
local HAS_BAND: { [snapshot.Phase]: boolean? } =
  { failed = true, previous = true, switching = true, unsupported = true }

local M = {}

-- The last line of a partition: since when it is there, or how the update that goes to it is doing.
local function below(isUsed: boolean, version: snapshot.Version, view: areas.View, color: string, width: number): UiNode
  local current = view.data.current
  local words: string? = nil

  if isUsed then
    words = if version.installedAt then noctalia.formatTime("%x", version.installedAt) else nil
  elseif snapshot.isBusy(current.phase) and style.motionSpeed() > 0 then
    return ui.row({ key = "meter", height = style.text(BELOW), align = "center" }, {
      meter.running(motion.sweep(view.state), color, width, BAR),
    })
  else
    words = text.time(current)
  end

  return label.quiet(words or " ", { key = "below", maxWidth = width })
end

local function slot(root: string, version: snapshot.Version, view: areas.View, width: number): UiNode
  local phase = view.data.current.phase
  local isUsed = root == version.root
  local isMarked = isUsed or phase == "ready"
  local color = style.color(if isUsed then "primary" else text.look(phase).color)
  local room = width - 2 * SLOT_PADDING
  local top = {
    label.value(root, { key = "root", fontSize = style.TYPE.header, fontWeight = "bold", color = color }),
    ui.spacer({ key = "room", flexGrow = 1 }),
  }

  if not isUsed and actions.has(phase, "back") then
    local function back()
      view.handlers.run("back")
    end

    table.insert(
      top,
      header.button("back", "history", noctalia.tr("versions.back", { root = root }), back, view.canAct)
    )
  end

  return ui.column({
    key = root,
    width = width,
    minHeight = style.text(SLOT),
    padding = SLOT_PADDING,
    gap = GAP.mark,
    radius = style.softened(SLOT_RADIUS),
    fill = if isMarked then `{color}/0.12` else nil,
    border = if isMarked then `{color}/0.6` else "outline_variant",
  }, {
    ui.row({ key = "top", height = style.CONTROL.sm, align = "center" }, top),
    label.value(noctalia.tr(`areas.slot.{if isUsed then "used" else phase}`), { key = "state", maxWidth = room }),
    below(isUsed, version, view, color, room),
  })
end

local function system(view: areas.View): UiNode
  local current = view.data.current
  local version = current.version
  local width = style.inside(view.width)
  local hasUpdate = selection.hasSystem(current.phase)
  local time = if snapshot.isBusy(current.phase) then text.time(current) else nil
  -- The band above has the title of these.
  local heading = if HAS_BAND[current.phase] then noctalia.tr("system.title") else text.title(current.phase)
  local children = {
    title.draw(heading, if time then { label.quiet(time, { key = "time" }) } else nil),
  }

  if version then
    local part = (width - ARROW - 2 * GAP.icon) / 2
    local isMoving = hasUpdate or snapshot.isBusy(current.phase) or current.phase == "ready"

    table.insert(
      children,
      ui.row({ key = "slots", gap = GAP.icon, align = "center" }, {
        slot(ROOTS[1], version, view, part),
        ui.glyph({
          key = "arrow",
          name = if version.root == ROOTS[1] then "arrow-right" else "arrow-left",
          size = ARROW,
          color = if isMoving then style.color(text.look(current.phase).color) else "outline_variant",
        }),
        slot(ROOTS[2], version, view, part),
      })
    )
  end

  if hasUpdate then
    local words = text.action("update", current.phase)
    table.insert(children, areas.updateButton(view, { selection.SYSTEM }, words, true, true))
  end

  table.insert(children, areas.systemButton(view) :: any)

  return style.card({ key = "system" }, children)
end

local function row(item: checklist.Row, view: areas.View, width: number): UiNode
  local value = label.quiet(item.value, { key = "value", color = item.valueColor })
  local ending = if item.isUpdating
    then spinner.draw(view.state, style.CONTROL.sm)
    else header.button("update", "download", noctalia.tr("apps.update_one", { name = item.name }), function()
      view.handlers.update({ item.id })
    end, item.canCheck and view.canAct)

  return ui.row({ key = item.id, width = width, height = ROW, gap = GAP.block, align = "center" }, {
    item.icon,
    label.value(item.name, {
      key = "name",
      flexGrow = 1,
      maxWidth = width - GLYPH - style.CONTROL.sm - 3 * GAP.block - style.text(STATE_WIDTH),
    }),
    value,
    ending,
  })
end

local function rows(found: areas.Area, view: areas.View, width: number): UiNode
  local isLong = #found.rows > OPEN_ROWS
  local children: { UiNode } = {}

  for i, item in found.rows do
    children[i] = row(item, view, if isLong then checklist.insideScroll(width) else width)
  end

  return checklist.scrolling(children, width, ROW, OPEN_ROWS)
end

local function area(found: areas.Area, view: areas.View): { UiNode }
  local width = style.inside(view.width)
  local isOpen = view.opened == found.id and #found.rows > 0
  local hasRows = #found.rows > 0
  local room = width - GLYPH - GAP.block - (if hasRows then style.text(BUTTON_WIDTH) + GAP.block else 0)
  local words = ui.row({
    key = "words",
    width = room + GLYPH + GAP.block,
    minHeight = style.text(LINE),
    gap = GAP.block,
    align = "center",
    radius = style.softened(RADIUS),
    onClick = if hasRows
      then function()
        view.handlers.open(found.id)
      end
      else nil,
  }, {
    ui.glyph({ key = "glyph", name = found.glyph, size = GLYPH, color = "on_surface_variant" }),
    ui.column({ key = "texts", width = room, gap = GAP.mark, justify = "center" }, {
      ui.row({ key = "head", gap = GAP.icon, align = "center" }, {
        label.value(found.name, { key = "name", fontWeight = "semibold" }),
        ui.glyph({
          key = "chevron",
          name = if isOpen then "chevron-up" else "chevron-down",
          size = CHEVRON,
          color = "on_surface_variant",
          visible = hasRows,
        }),
      }),
      label.quiet(found.detail, {
        key = "detail",
        color = if found.hasFailed then "error" else nil,
        maxWidth = room,
      }),
    }),
  })
  local children = { if hasRows then lit.on(found.id, words) else words }

  if hasRows then
    table.insert(children, ui.spacer({ key = "room", flexGrow = 1 }))
    table.insert(children, areas.updateButton(view, found.ids, noctalia.tr("updates.nothing"), false, #found.ids > 0))
  end

  local nodes = { ui.row({ key = found.id, width = width, align = "center" }, children) }

  if isOpen then
    table.insert(nodes, rows(found, view, width))
  end

  return nodes
end

function M.draw(view: areas.View): UiNode
  local apps, containers = areas.apps(view.data), areas.containers(view.data)
  local others = if apps then area(apps, view) else {}

  if containers then
    if #others > 0 then
      table.insert(others, ui.separator({ key = "line" }))
    end

    local nodes = area(containers, view)
    table.move(nodes, 1, #nodes, #others + 1, others)
  end

  local cards = { system(view) }

  if #others > 0 then
    table.insert(cards, style.card({ key = "others" }, others))
  end

  return ui.column({ key = "slots", gap = GAP.block, align = "stretch" }, cards)
end

return table.freeze(M)
