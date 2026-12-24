--!strict
-- The main card: what the system is doing and the button for it, or a question before something that
-- restarts the computer.

local actions = require("../lib/actions.luau")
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
  fill: string,
  onFill: string,
  title: string,
  detail: string,
  note: string?,
  buttons: { Button },
  isRunning: boolean,
}

local SPACE, TYPE = style.SPACE, style.TYPE
local BADGE = style.CONTROL.lg
local SLIDE = SPACE.sm
local TRACK = SPACE.xs
local SWEEP_PART = 0.35 -- of the track, for the piece that runs along it
local LEAST_WORDS = 2 * TYPE.title + 3 * TYPE.caption -- a title and two lines
local MAX_LINES = 5
local MAX_NOTE_LINES = 3
local UNDER_WAY: { [snapshot.Phase]: actions.Action? } = {
  installing = "cancel",
  stopping = "cancel",
  switching = "keep",
}

local M = {}

local function badge(content: Content): UiNode
  return ui.column({
    key = "badge",
    width = BADGE,
    height = BADGE,
    radius = style.round(BADGE),
    fill = content.fill,
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = content.glyph, size = TYPE.header, color = content.onFill }) })
end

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

local function runningBar(state: motion.Motion, width: number): UiNode
  local piece = width * SWEEP_PART

  return ui.row({
    key = "running",
    width = width,
    height = TRACK,
    radius = style.round(TRACK),
    fill = "primary/0.2",
    clip = true,
  }, {
    ui.box({
      width = piece,
      height = TRACK,
      radius = style.round(TRACK),
      fill = "primary",
      translateX = motion.sweep(state) * (width + piece) - piece,
    }),
  })
end

local function question(confirmation: actions.Confirmation, current: snapshot.Snapshot, handlers: Handlers): Content
  local other = if current.version and current.version.root == "A" then "B" else "A"
  local look = text.look(if confirmation == "restart" then "ready" else "previous")

  return {
    key = `confirm:{confirmation}`,
    glyph = text.actionGlyph(confirmation),
    fill = look.fill,
    onFill = look.onFill,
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

-- A button that shows what is under way. It keeps the running bar and the cards in place.
local function spent(action: actions.Action, phase: snapshot.Phase): Button
  return {
    key = action,
    label = text.action(action, phase),
    glyph = text.actionGlyph(action),
    variant = "secondary",
    isEnabled = false,
    onClick = function() end,
  }
end

local function restarting(phase: snapshot.Phase): Content
  local look = text.look("ready")

  return {
    key = "restarting",
    glyph = text.actionGlyph("restart"),
    fill = look.fill,
    onFill = look.onFill,
    title = noctalia.tr("restarting.title"),
    detail = noctalia.tr("restarting.detail"),
    buttons = { spent("restart", phase) },
    isRunning = true,
  }
end

local function status(current: snapshot.Snapshot, handlers: Handlers): Content
  local phase = current.phase
  local look = text.look(phase)
  local buttons: { Button } = {}

  for _, action in actions.list(phase) do
    -- Going back has its place beside the other version, and checking gives way to a real task.
    if action == "back" or (action == "check" and #buttons > 0) then
      continue
    end

    local isMain = #buttons == 0 and action ~= "cancel" and phase ~= "current"
    local variant: Variant = if isMain then "primary" else "secondary"
    table.insert(buttons, {
      key = action,
      label = text.action(action, phase),
      glyph = text.actionGlyph(action),
      variant = variant,
      isEnabled = not (action == "check" and current.isChecking),
      onClick = function()
        handlers.run(action)
      end,
    })
  end

  local under = UNDER_WAY[phase]

  if under then
    table.insert(buttons, spent(under, phase))
  end

  return {
    key = phase,
    glyph = look.glyph,
    fill = look.fill,
    onFill = look.onFill,
    title = text.title(phase),
    detail = text.detail(current),
    note = if phase == "failed" and current.failure ~= "" then current.failure else nil,
    buttons = buttons,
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
  confirmation: actions.Confirmation?,
  state: motion.Motion,
  width: number,
  handlers: Handlers
): UiNode
  local content = status(current, handlers)

  if current.isRestarting then
    content = restarting(current.phase)
  elseif confirmation then
    content = question(confirmation, current, handlers)
  end

  local room = width - 2 * SPACE.lg
  motion.show(state, content.key)
  local entrance = motion.entrance(state)

  local footer: { UiNode } = {}

  -- Without motion the bar would be an empty track, which reads as no progress at all.
  if content.isRunning and style.motionSpeed() > 0 then
    table.insert(footer, runningBar(state, room))
  end

  if #content.buttons > 0 then
    table.insert(footer, buttonRow(content.buttons, state))
  end

  local children = {
    ui.row({ key = "head", gap = SPACE.md, align = "center" }, {
      badge(content),
      words(content, room - BADGE - SPACE.md),
    }),
  }

  if #footer > 0 then
    table.insert(children, ui.column({ key = "footer", gap = SPACE.lg, align = "stretch" }, footer))
  end

  return style.card("hero", {
    ui.column({
      key = content.key,
      -- The same height in every state, so that the cards below stay where they are.
      minHeight = if #footer > 0 then style.text(LEAST_WORDS) + SPACE.lg + style.CONTROL.md else 0,
      gap = SPACE.lg,
      align = "stretch",
      justify = "space_between",
      opacity = motion.opacity(entrance),
      translateY = (1 - entrance) * SLIDE,
    }, children),
  })
end

return table.freeze(M)
