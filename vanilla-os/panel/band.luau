--!strict
-- The band at the top: what is new or under way, or a question before something that restarts the
-- computer. With nothing to say it is not there.

local actions = require("../lib/actions.luau")
local flatpak = require("../lib/flatpak.luau")
local line = require("./line.luau")
local motion = require("./motion.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Handlers = { run: (actions.Action) -> (), confirm: () -> (), dismiss: () -> () }

type Variant = "primary" | "secondary"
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

local SPACE, TYPE = style.SPACE, style.TYPE
local ICON = SPACE.lg + SPACE.sm
local SLIDE = SPACE.sm
local TRACK = SPACE.xs
local SWEEP_PART = 0.35 -- of the track, for the piece that runs along it
local LEAST_WORDS = 48 -- a title and one line
local TINT = 0.14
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
      variant = button.variant,
      controlSize = "md",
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

local function runningBar(state: motion.Motion, color: string, width: number): UiNode
  local piece = width * SWEEP_PART

  return ui.row({
    key = "running",
    width = width,
    height = TRACK,
    radius = style.round(TRACK),
    fill = `{color}/0.2`,
    clip = true,
  }, {
    ui.box({
      width = piece,
      height = TRACK,
      radius = style.round(TRACK),
      fill = color,
      translateX = motion.sweep(state) * (width + piece) - piece,
    }),
  })
end

local function question(confirmation: actions.Confirmation, current: snapshot.Snapshot, handlers: Handlers): Content
  local other = if current.version then snapshot.otherRoot(current.version) else ""
  local look = text.look(if confirmation == "restart" then "ready" else "previous")

  return {
    key = `confirm:{confirmation}`,
    glyph = text.actionGlyph(confirmation),
    color = look.color,
    title = noctalia.tr(`confirm.{confirmation}.title`, { root = other }),
    detail = noctalia.tr(`confirm.{confirmation}.detail`, { root = other }),
    buttons = {
      { key = "dismiss", label = noctalia.tr("confirm.dismiss"), variant = "secondary", onClick = handlers.dismiss },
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
    color = look.color,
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
    local variant: Variant = if i == 1 then "primary" else "secondary"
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
    color = "primary",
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
    color = look.color,
    title = if isCancelled then noctalia.tr("band.cancelled") else title,
    detail = if hasBoth then noctalia.tr("band.both") else text.detail(current),
    note = if phase == "failed" and current.failure ~= "" then current.failure else nil,
    buttons = buttons(phase, handlers),
    isRunning = snapshot.isBusy(phase),
  }
end

local function words(content: Content, width: number): UiNode
  local children = {
    ui.label({
      key = "title",
      text = content.title,
      fontSize = TYPE.title,
      fontWeight = "semibold",
      maxWidth = width,
      maxLines = 2,
    }),
    ui.label({
      key = "detail",
      text = content.detail,
      fontSize = TYPE.caption,
      color = "on_surface_variant",
      maxWidth = width,
      maxLines = MAX_LINES,
    }),
  }

  if content.note then
    table.insert(
      children,
      ui.label({
        key = "note",
        text = content.note,
        fontSize = TYPE.mini,
        color = "error",
        maxWidth = width,
        maxLines = MAX_NOTE_LINES,
      })
    )
  end

  return ui.column({ key = "words", width = width, gap = SPACE.xs, align = "start" }, children)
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

  local room = width - 2 * SPACE.lg
  local entrance = motion.entrance(state)
  local children = {
    ui.row({ key = "head", gap = SPACE.md, align = "center" }, {
      -- As wide as the badges below, so that all titles line up.
      ui.row({ key = "icon", width = line.BADGE, justify = "center" }, {
        ui.glyph({ key = "glyph", name = content.glyph, size = ICON, color = content.color }),
      }),
      words(content, room - line.BADGE - SPACE.md),
    }),
  }

  -- Without motion the bar would be an empty track, which reads as no progress at all.
  if content.isRunning and style.motionSpeed() > 0 then
    table.insert(children, runningBar(state, content.color, room))
  end

  if #content.buttons > 0 then
    table.insert(children, buttonRow(content.buttons, state))
  end

  return ui.column({
    key = "band",
    padding = SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = if content.color == "on_surface" then "surface_container_highest" else `{content.color}/{TINT}`,
    align = "stretch",
  }, {
    ui.column({
      key = content.key,
      -- Room for the bar, so that the cards below stay where they are when an update starts.
      minHeight = style.text(LEAST_WORDS) + SPACE.md + TRACK,
      gap = SPACE.md,
      align = "stretch",
      justify = "center",
      opacity = motion.opacity(entrance),
      translateY = (1 - entrance) * SLIDE,
    }, children),
  })
end

return table.freeze(M)
