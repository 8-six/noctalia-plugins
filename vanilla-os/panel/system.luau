--!strict
-- The card of the system: what it runs or gets, how its update goes, and the one button it needs.

local actions = require("../lib/actions.luau")
local areas = require("./areas.luau")
local changes = require("./changes.luau")
local diagnosis = require("./diagnosis.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local live = require("./live.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local notice = require("./notice.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

type Button = { action: actions.Action, variant: "primary" | "outline" }

local BAR = 6
local ENDING_WIDTH = 100 -- of "levou 2 min 14 s"
local LINK_WIDTH = 110

local BUTTONS: { [snapshot.Phase]: Button? } = {
  unknown = { action = "check", variant = "outline" },
  available = { action = "update", variant = "primary" },
  downloading = { action = "cancel", variant = "outline" },
  ready = { action = "restart", variant = "primary" },
  failed = { action = "update", variant = "primary" },
}

-- What ABRoot's log tells about. It says nothing of a change of the version that starts.
local TOLD: { [snapshot.Phase]: boolean? } =
  { downloading = true, installing = true, stopping = true, ready = true, failed = true }

local M = {}

local function button(view: areas.View): UiNode?
  local current = view.data.current
  local found = BUTTONS[current.phase]

  if found == nil then
    return nil
  end

  return ui.button({
    key = found.action,
    text = text.action(found.action, current.phase),
    glyph = text.actionGlyph(found.action),
    fontSize = style.TYPE.caption,
    variant = found.variant,
    controlSize = "sm",
    contentAlign = "center",
    enabled = view.canAct and not current.isChecking,
    onClick = function()
      if motion.takesClicks(view.state) then
        view.handlers.run(found.action)
      end
    end,
  })
end

local function heading(view: areas.View, width: number): UiNode
  local current = view.data.current
  local version = current.version
  local color = style.color(text.look(current.phase).color)
  local hasLog = view.told.system ~= nil and TOLD[current.phase] == true
  local ending = if version and current.phase == "available"
    then `{version.root} → {snapshot.otherRoot(version)}`
    else text.time(current)
  local endingWidth = if ending then style.text(ENDING_WIDTH) else 0
  local room = width
    - (if ending then endingWidth + style.GAP.icon else 0)
    - (if hasLog then style.CONTROL.sm + style.GAP.icon else 0)
  local children = {
    ui.column({ key = "words", width = room, gap = style.GAP.mark }, {
      label.value(noctalia.tr("system.title"), { key = "name", fontWeight = "semibold", maxWidth = room }),
      label.quiet(text.title(current.phase), { key = "phase", color = color, maxWidth = room }),
    }),
  }

  if ending then
    table.insert(children, label.cell(endingWidth, "end", label.quiet(ending, { key = "ending" })))
  end

  if hasLog then
    table.insert(
      children,
      header.button("log", "file-text", noctalia.tr("log.show"), function()
        view.handlers.log("system")
      end)
    )
  end

  return ui.row({ key = "heading", gap = style.GAP.icon, align = "center" }, children)
end

-- What is known of an update before it starts.
local function ahead(view: areas.View, width: number): { UiNode }
  local nodes: { UiNode } = {}

  if #view.changes > 0 then
    local room = width - style.text(LINK_WIDTH)
    table.insert(
      nodes,
      ui.row({ key = "changes", align = "center" }, {
        label.quiet(changes.summary(view.changes), { key = "summary", flexGrow = 1, maxWidth = room, maxLines = 2 }),
        link.draw("changes", noctalia.tr("changes.show"), view.handlers.changes, style.color("primary")),
      })
    )
  end

  if view.freeBytes and diagnosis.isLittle(view.freeBytes) then
    table.insert(
      nodes,
      notice.draw({
        key = "space",
        title = noctalia.tr("diagnosis.little"),
        detail = noctalia.tr("diagnosis.little_detail", { size = text.bytes(view.freeBytes) }),
      }, width)
    )
  end

  return nodes
end

-- nil without ABRoot.
function M.draw(view: areas.View): UiNode?
  local current, told = view.data.current, view.told

  if current.phase == "unsupported" then
    return nil
  end

  local width = style.inside(view.width)
  local root = if current.version then snapshot.otherRoot(current.version) else ""
  local children = { heading(view, width) }
  local nodes: { UiNode } = {}

  if current.phase == "failed" and current.problem then
    table.insert(children, notice.problem(current.problem, width, root, told.system == nil))
  elseif current.phase == "available" then
    nodes = ahead(view, width)
    table.move(nodes, 1, #nodes, #children + 1, children)
  end

  if told.system and TOLD[current.phase] then
    nodes = live.draw({
      system = told.system,
      phase = current.phase,
      root = root,
      state = view.state,
      width = width,
    })
    table.move(nodes, 1, #nodes, #children + 1, children)
  elseif snapshot.isBusy(current.phase) and style.motionSpeed() > 0 then
    local color = style.color(text.look(current.phase).color)
    table.insert(children, meter.running(motion.sweep(view.state), color, width, BAR))
  end

  table.insert(children, button(view) :: any)

  return style.card({ key = "system" }, children)
end

return table.freeze(M)
