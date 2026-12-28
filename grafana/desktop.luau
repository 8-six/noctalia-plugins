--!strict
-- [[desktop_widget]] One card on the desktop, drawn as in the panel.

local body = require("./ui/body.luau")
local cardlib = require("./lib/card.luau")
local interaction = require("./lib/interaction.luau")
local looks = require("./lib/look.luau")
local motion = require("./shared/motion.luau")
local palette = require("./ui/palette.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local viewer = require("./lib/viewer.luau")

local MIN_WIDTH, MAX_WIDTH = 160, 1600
local MIN_HEIGHT, MAX_HEIGHT = 40, 1000
local PADDING = style.SPACE.xs -- the shell draws the background and its padding
local HEADER = style.CONTROL.md

local width = math.clamp(viewer.setting("width", 360) // 1, MIN_WIDTH, MAX_WIDTH)
local height = math.clamp(viewer.setting("height", 140) // 1, MIN_HEIGHT, MAX_HEIGHT)

local animator = motion.new()
local chart = interaction.new()
local look = looks.read()
local hasRevealed = false
local pointed = { frame = false, chart = false } -- only the innermost of the two hears the pointer
local isQueued = false
local view: viewer.Viewer

-- Several changes in a row become one draw, on the next frame.
local function queueDraw()
  if isQueued then
    return
  end

  isQueued = true
  desktopWidget.setNeedsFrameTick(true)
end

local function header(title: string): UiNode
  local state = viewer.state(view, 1)
  local isOld = state ~= nil and (state.isStale or state.status == "error") and state.fetchedAt ~= nil
  local children = {
    ui.label({
      text = title,
      fontSize = style.TYPE.body,
      fontWeight = "semibold",
      flexGrow = 1,
      maxLines = 1,
    }),
  }

  if state and isOld then
    table.insert(
      children,
      ui.label({ text = text.age(state.fetchedAt), fontSize = style.TYPE.mini, color = palette.warning() })
    )
  end

  return ui.row(
    { key = "header", width = width, height = HEADER, paddingH = PADDING, gap = style.SPACE.sm, align = "center" },
    children
  )
end

local function tween(key: string, target: number, spec: motion.Spec): number
  if key ~= "reveal" or hasRevealed then
    return motion.value(animator, key, target, spec)
  end

  hasRevealed = true

  return motion.enter(animator, key, 0, target, spec)
end

-- A click stays with the widget, which opens the card.
local events = interaction.events(chart, {
  onChange = queueDraw,
  onEnter = function(isIn)
    pointed.chart = isIn
  end,
  canPick = false,
})

local function content(): UiNode
  if not view.cards[1] then
    local isEmpty = view.config ~= nil and #view.config.cards == 0
    local message = if isEmpty
      then noctalia.tr("widget.no_cards")
      else noctalia.tr("widget.not_found", { card = view.references[1] })

    return ui.row({ key = "missing", width = width, height = height, align = "center", justify = "center" }, {
      ui.label({
        text = message,
        fontSize = style.TYPE.body,
        color = "on_surface_variant",
        maxWidth = width - 2 * PADDING,
      }),
    })
  end

  return body.draw({
    state = viewer.state(view, 1),
    width = width,
    height = height,
    padding = PADDING,
    tween = tween,
    look = looks.forCard(look, view.cards[1].look),
    chart = chart,
    events = events,
    actions = {},
  })
end

local function draw()
  isQueued = false
  local card = view.cards[1]
  local children: { UiNode } = {}

  if card and viewer.setting("show_title", true) then
    table.insert(children, header(cardlib.title(card)))
  end

  table.insert(children, content())

  desktopWidget.render(ui.column({
    width = width,
    gap = 0,
    align = "start",
    radius = style.radius(style.RADIUS.md),
    fill = if card and (pointed.frame or pointed.chart) then "on_surface/0.06" else nil,
    onHover = function(isIn)
      pointed.frame = isIn == "true"
      queueDraw()
    end,
    onClick = function()
      viewer.openPanel(view, false)
    end,
  }, children))
end

local function isMoving(): boolean
  local isWaiting = view.cards[1] and body.isWaiting(viewer.state(view, 1))
  return isWaiting or motion.isActive(animator)
end

function onFrameTick(deltaMs: any)
  local wasMoving = motion.tick(animator, tonumber(deltaMs) or 16)

  if isQueued or wasMoving or isMoving() then
    draw()
  end

  if not (isQueued or isMoving()) then
    desktopWidget.setNeedsFrameTick(false)
  end
end

local function followShell()
  style.follow(look.textScale)
  motion.readShell(animator)
  animator.isEnabled = animator.isEnabled and look.isAnimated
end

function update()
  followShell()
  noctalia.setUpdateInterval(viewer.tick(view))
  queueDraw()
end

followShell()
view = viewer.new("desktop", { viewer.setting("card", "") }, queueDraw)
draw()
queueDraw()
