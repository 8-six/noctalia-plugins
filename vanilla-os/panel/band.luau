--!strict
-- The card at the top: what is new or under way, or a question before something that restarts the
-- computer. With nothing to say it is not there.

local actions = require("../lib/actions.luau")
local flatpak = require("../lib/flatpak.luau")
local label = require("../ui/label.luau")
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
  detail: string,
  note: string?,
  buttons: { Button },
  isRunning: boolean,
}

local SPACE, GAP = style.SPACE, style.GAP
local GLYPH = 16
local SLIDE = SPACE.sm
local RUNNING_WIDTH, RUNNING_HEIGHT = 88, 10
local MAX_LINES = 5
local MAX_NOTE_LINES = 3
-- What to do about the version itself is here. The other actions are in the card of updates.
local OWN: { [snapshot.Phase]: { actions.Action }? } = { previous = { "keep", "restart" } }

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
    detail = noctalia.tr("restarting.detail"),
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

-- Without an update of the system, the apps have the band.
local function ofApps(apps: flatpak.Apps?): Content?
  if apps == nil or #apps.list == 0 then
    return nil
  end

  local isUpdating = apps.updating ~= nil

  return {
    key = "apps",
    glyph = "apps",
    color = style.color("primary"),
    title = if isUpdating then noctalia.tr("band.updating_apps") else noctalia.trp("band.count", #apps.list),
    detail = noctalia.tr(if isUpdating then "detail.downloading" else "band.apps"),
    buttons = {},
    isRunning = isUpdating,
  }
end

local function status(current: snapshot.Snapshot, apps: flatpak.Apps?, handlers: Handlers): Content?
  local phase = current.phase
  local look = text.look(phase)
  local isResting = phase == "current" or phase == "unknown"

  local isCancelled = text.isCancelled(current)

  if isResting and not isCancelled then
    return ofApps(apps)
  end

  local count = if apps then #apps.list else 0
  local hasBoth = phase == "available" and count > 0 and not isCancelled
  local title = if hasBoth then noctalia.trp("band.count", count + 1) else text.title(phase)

  return {
    key = phase,
    glyph = look.glyph,
    color = style.color(look.color),
    title = if isCancelled then noctalia.tr("band.cancelled") else title,
    detail = if hasBoth then noctalia.tr("band.both") else text.detail(current),
    note = if phase == "failed" and current.failure ~= "" then current.failure else nil,
    buttons = buttons(phase, handlers),
    isRunning = snapshot.isBusy(phase),
  }
end

-- The meter that runs stands beside the title, so that the cards below stay where they are when an update starts.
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

function M.isRunning(current: snapshot.Snapshot?): boolean
  return current ~= nil and (current.isRestarting or snapshot.isBusy(current.phase))
end

function M.draw(
  current: snapshot.Snapshot,
  apps: flatpak.Apps?,
  confirmation: actions.Confirmation?,
  state: motion.Motion,
  width: number,
  handlers: Handlers
): UiNode?
  local content = status(current, apps, handlers)

  if current.isRestarting then
    content = restarting()
  elseif confirmation then
    content = question(confirmation, current, handlers)
  end

  motion.show(state, if content then content.key else "nothing")

  if content == nil then
    return nil
  end

  local inside = style.inside(width)
  local entrance = motion.entrance(state)
  local children = {
    head(content, state, inside),
    label.quiet(content.detail, { key = "detail", maxWidth = inside, maxLines = MAX_LINES }),
  }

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
    ui.column({
      key = content.key,
      gap = GAP.block,
      align = "stretch",
      opacity = motion.opacity(entrance),
      translateY = (1 - entrance) * SLIDE,
    }, children),
  })
end

return table.freeze(M)
