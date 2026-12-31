--!strict
-- The card of the system: what it runs or gets, how its update goes, and the one button it needs.

local actions = require("../lib/actions.luau")
local areas = require("./areas.luau")
local gauges = require("./gauges.luau")
local label = require("../shared/label.luau")
local live = require("./live.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local snapshot = require("../lib/snapshot.luau")
local stages = require("./stages.luau")
local steps = require("./steps.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

type Button = { action: actions.Action, variant: "primary" | "outline" }

local BAR = 6
local ENDING_WIDTH = 100 -- of "levou 2 min 14 s"
local MAX_LINES = 5

local DESIGNS: { [style.Progress]: (stages.View) -> { UiNode } } = {
  steps = steps.draw,
  console = live.draw,
  gauges = gauges.draw,
}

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

local function heading(current: snapshot.Snapshot, width: number): UiNode
  local version = current.version
  local color = style.color(text.look(current.phase).color)
  local ending = if version and current.phase == "available"
    then `{version.root} → {snapshot.otherRoot(version)}`
    else text.time(current)
  local endingWidth = if ending then style.text(ENDING_WIDTH) else 0
  local room = width - endingWidth
  local children = {
    ui.column({ key = "words", width = room, gap = style.GAP.mark }, {
      label.value(noctalia.tr("system.title"), { key = "name", fontWeight = "semibold", maxWidth = room }),
      label.quiet(text.title(current.phase), { key = "phase", color = color, maxWidth = room }),
    }),
  }

  if ending then
    table.insert(children, label.cell(endingWidth, "end", label.quiet(ending, { key = "ending" })))
  end

  return ui.row({ key = "heading", align = "center" }, children)
end

local function failure(current: snapshot.Snapshot, width: number): { UiNode }
  local nodes: { UiNode } =
    { label.quiet(text.detail(current) or "", { key = "detail", maxWidth = width, maxLines = MAX_LINES }) }

  if current.failure and current.failure ~= "" then
    table.insert(
      nodes,
      label.quiet(current.failure, { key = "failure", color = "error", maxWidth = width, maxLines = MAX_LINES })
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
  local children = { heading(current, width) }
  local nodes: { UiNode } = {}

  if current.phase == "failed" then
    nodes = failure(current, width)
    table.move(nodes, 1, #nodes, #children + 1, children)
  end

  if told.system and TOLD[current.phase] then
    nodes = DESIGNS[style.progress()]({
      system = told.system,
      phase = current.phase,
      root = if current.version then snapshot.otherRoot(current.version) else "",
      state = view.state,
      width = width,
      isLogOpen = view.isLogOpen,
      onLog = function()
        view.handlers.log("system")
      end,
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
