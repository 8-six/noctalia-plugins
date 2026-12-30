--!strict
-- The card of an update under way: a bar for each of its three steps, for how long it has run, and the one button that
-- goes with the step.

local actions = require("../lib/actions.luau")
local label = require("../shared/label.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

type Button = { action: actions.Action, label: string, variant: "primary" | "outline" }

local GAP = style.GAP
local GLYPH, BAR, BAR_RADIUS = 16, 6, 2
local TIME_WIDTH = 90 -- of "2 min 14 s"
local RESTING = 0.5 -- of the color, for the running bar when the shell does not move
local NAMES = { "step.download", "step.install", "step.restart" }
local STEPS: { [snapshot.Phase]: number? } = { downloading = 1, stopping = 1, installing = 2, ready = 3 }
local BUTTONS: { [snapshot.Phase]: Button? } = {
  downloading = { action = "cancel", label = "step.cancel", variant = "outline" },
  ready = { action = "restart", label = "action.restart", variant = "primary" },
}

local M = {}

function M.has(current: snapshot.Snapshot): boolean
  return STEPS[current.phase] ~= nil and not current.isRestarting
end

local function heading(current: snapshot.Snapshot, color: string, width: number): UiNode
  local time = text.time(current)
  local taken = if time then style.text(TIME_WIDTH) + style.SPACE.md else 0
  local children = {
    ui.glyph({ key = "glyph", name = text.look(current.phase).glyph, size = GLYPH, color = color }),
    label.value(text.title(current.phase), {
      key = "title",
      fontWeight = "semibold",
      flexGrow = 1,
      maxWidth = width - GLYPH - style.SPACE.sm - taken,
      maxLines = 2,
    }),
  }

  if time then
    table.insert(children, label.quiet(time, { key = "time" }))
  end

  return ui.row({ key = "head", gap = style.SPACE.sm, align = "center" }, children)
end

local function bar(step: number, current: number, color: string, state: motion.Motion, width: number): UiNode
  local isRunning = step == current and step < #NAMES

  if isRunning and style.motionSpeed() > 0 then
    return meter.running(motion.sweep(state), color, width, BAR)
  end

  local fill = if step > current then style.TRACK elseif isRunning then `{color}/{RESTING}` else color

  return ui.box({ width = width, height = BAR, radius = style.softened(BAR_RADIUS), fill = fill })
end

function M.draw(current: snapshot.Snapshot, state: motion.Motion, width: number, run: (actions.Action) -> ()): UiNode?
  local phase = current.phase
  local at = STEPS[phase]

  if at == nil then
    return nil
  end

  local color = style.color(text.look(phase).color)
  local room = style.inside(width)
  local part = (room - (#NAMES - 1) * GAP.icon) / #NAMES
  local steps: { UiNode } = {}

  for i, name in NAMES do
    steps[i] = ui.column({ key = name, width = part, gap = GAP.icon, align = "start" }, {
      bar(i, at, color, state, part),
      label.quiet(noctalia.tr(name), {
        key = "name",
        color = if i == at then "on_surface" else nil,
        fontWeight = if i == at then "semibold" else nil,
      }),
    })
  end

  local children = { heading(current, color, room), ui.row({ key = "steps", gap = GAP.icon }, steps) }
  local button = BUTTONS[phase]

  if button then
    table.insert(
      children,
      ui.button({
        key = button.action,
        text = noctalia.tr(button.label),
        glyph = text.actionGlyph(button.action),
        fontSize = style.TYPE.caption,
        variant = button.variant,
        controlSize = "sm",
        contentAlign = "center",
        onClick = function()
          if motion.takesClicks(state) then
            run(button.action)
          end
        end,
      })
    )
  end

  return style.card({ key = "band" }, { motion.enter(state, phase, children) })
end

return table.freeze(M)
