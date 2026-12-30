--!strict
-- The card at the top: what needs the user, such as a failure, or a question before something that restarts the
-- computer. With nothing to say it is not there.

local actions = require("../lib/actions.luau")
local label = require("../shared/label.luau")
local meter = require("../ui/meter.luau")
local motion = require("./motion.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Handlers = { run: (actions.Action) -> (), confirm: () -> (), dismiss: () -> () }

type Variant = "primary" | "outline"
type Button = { key: string, label: string, glyph: string?, variant: Variant, isEnabled: boolean?, onClick: () -> () }
type Content = {
  key: string,
  glyph: string,
  color: string,
  title: string,
  detail: string?,
  note: string?,
  buttons: { Button },
  isRunning: boolean,
}

local SPACE = style.SPACE
local GLYPH = 16
local RUNNING_WIDTH, RUNNING_HEIGHT = 88, 10
local MAX_LINES = 5
local MAX_NOTE_LINES = 3
-- What to do about the version itself is here. The other actions are in the card of updates.
local OWN: { [snapshot.Phase]: { actions.Action }? } = { previous = { "keep", "restart" } }
-- A new version and an update under way have cards of their own.
local QUIET: { [snapshot.Phase]: boolean? } = {
  unknown = true,
  current = true,
  available = true,
  downloading = true,
  installing = true,
  stopping = true,
  ready = true,
}

local M = {}

local function buttonRow(buttons: { Button }, state: motion.Motion): UiNode
  local children: { UiNode } = {}

  for i, button in buttons do
    children[i] = ui.button({
      key = button.key,
      text = button.label,
      glyph = button.glyph,
      fontSize = style.TYPE.caption,
      variant = button.variant,
      controlSize = "sm",
      contentAlign = "center",
      flexGrow = if style.isTextLarge() then 0 else 1,
      enabled = button.isEnabled ~= false,
      onClick = function()
        if motion.takesClicks(state) then
          button.onClick()
        end
      end,
    })
  end

  if style.isTextLarge() then
    return ui.column({ key = "stack", gap = SPACE.sm, align = "stretch" }, children)
  end

  return ui.row({ key = "buttons", gap = SPACE.sm }, children)
end

local function question(confirmation: actions.Confirmation, current: snapshot.Snapshot, handlers: Handlers): Content
  local other = if current.version then snapshot.otherRoot(current.version) else ""
  local look = text.look(if confirmation == "restart" then "ready" else "previous")

  return {
    key = `confirm:{confirmation}`,
    glyph = text.actionGlyph(confirmation),
    color = style.color(look.color),
    title = noctalia.tr(`confirm.{confirmation}.title`, { root = other }),
    detail = noctalia.tr(`confirm.{confirmation}.detail`, { root = other }),
    buttons = {
      { key = "dismiss", label = noctalia.tr("confirm.dismiss"), variant = "outline", onClick = handlers.dismiss },
      {
        key = "confirm",
        label = noctalia.tr(`confirm.{confirmation}.accept`),
        variant = "primary",
        onClick = handlers.confirm,
      },
    },
    isRunning = false,
  }
end

local function restarting(): Content
  local look = text.look("ready")

  return {
    key = "restarting",
    glyph = text.actionGlyph("restart"),
    color = style.color(look.color),
    title = noctalia.tr("restarting.title"),
    buttons = {},
    isRunning = true,
  }
end

local function buttons(phase: snapshot.Phase, handlers: Handlers): { Button }
  local own: { actions.Action } = OWN[phase] or {}
  local list: { Button } = {}

  for i, action in own do
    local variant: Variant = if i == 1 then "primary" else "outline"
    list[i] = {
      key = action,
      label = text.action(action, phase),
      glyph = text.actionGlyph(action),
      variant = variant,
      onClick = function()
        handlers.run(action)
      end,
    }
  end

  return list
end

local function status(current: snapshot.Snapshot, handlers: Handlers): Content?
  local phase = current.phase
  local look = text.look(phase)
  local isCancelled = text.isCancelled(current)

  if QUIET[phase] and not isCancelled then
    return nil
  end

  return {
    key = phase,
    glyph = look.glyph,
    color = style.color(look.color),
    title = if isCancelled then noctalia.tr("band.cancelled") else text.title(phase),
    detail = text.detail(current),
    note = if phase == "failed" and current.failure ~= "" then current.failure else nil,
    buttons = buttons(phase, handlers),
    isRunning = snapshot.isBusy(phase),
  }
end

local function head(content: Content, state: motion.Motion, width: number): UiNode
  -- Without motion it would be an empty track, which reads as no progress at all.
  local isRunning = content.isRunning and style.motionSpeed() > 0
  local room = width - GLYPH - SPACE.sm - (if isRunning then RUNNING_WIDTH + SPACE.md else 0)
  local children = {
    ui.glyph({ key = "glyph", name = content.glyph, size = GLYPH, color = content.color }),
    label.value(content.title, { key = "title", fontWeight = "semibold", maxWidth = room, maxLines = 2 }),
  }

  if isRunning then
    table.insert(children, ui.spacer({ key = "room", flexGrow = 1 }))
    table.insert(children, meter.running(motion.sweep(state), content.color, RUNNING_WIDTH, RUNNING_HEIGHT))
  end

  return ui.row({ key = "head", gap = SPACE.sm, align = "center" }, children)
end

-- Whether something moves at the top of the panel.
function M.isRunning(current: snapshot.Snapshot?): boolean
  return current ~= nil and (current.isRestarting or snapshot.isBusy(current.phase))
end

function M.draw(
  current: snapshot.Snapshot,
  confirmation: actions.Confirmation?,
  state: motion.Motion,
  width: number,
  handlers: Handlers
): UiNode?
  local content = status(current, handlers)

  if current.isRestarting then
    content = restarting()
  elseif confirmation then
    content = question(confirmation, current, handlers)
  end

  if content == nil then
    motion.show(state, "nothing")
    return nil
  end

  local inside = style.inside(width)
  local children = { head(content, state, inside) }

  if content.detail then
    table.insert(children, label.quiet(content.detail, { key = "detail", maxWidth = inside, maxLines = MAX_LINES }))
  end

  if content.note then
    table.insert(
      children,
      label.quiet(content.note, { key = "note", color = "error", maxWidth = inside, maxLines = MAX_NOTE_LINES })
    )
  end

  if #content.buttons > 0 then
    table.insert(children, buttonRow(content.buttons, state))
  end

  local isQuiet = content.color == "on_surface_variant"

  return style.card({ key = "band", accent = if isQuiet then nil else content.color }, {
    motion.enter(state, content.key, children),
  })
end

return table.freeze(M)
