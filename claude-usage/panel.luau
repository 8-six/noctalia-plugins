--!strict
-- [[panel]] A card for each account.

local account = require("./lib/account.luau")
local card = require("./panel/card.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local measure = require("./shared/measure.luau")
local mirror = require("./shared/mirror.luau")
local screen = require("./shared/screen.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")

local WIDTH = 420 - 2 * tokens.PANEL_PADDING -- of the manifest
local LEAVES = 96 + 2 * tokens.PANEL_PADDING -- of the screen, for the bar and the margins

local isOpen = false
local drawnAt = 0 -- the minute that the times are of

local function refresh()
  noctalia.state.set(keys.REFRESH, noctalia.nowMs())
end

local function top(state: account.State?, now: number): UiNode
  local at = if state then state.at else nil
  local isBusy = state == nil or state.isBusy

  return header.home("Claude", if at then text.ago(at, now) else noctalia.tr("waiting"), WIDTH, {
    header.button("refresh", "refresh", noctalia.tr("refresh"), refresh, not isBusy),
    header.button("settings", "settings", noctalia.tr("options"), noctalia.openSettings),
  })
end

-- Instead of the cards, or above them.
local function notice(state: account.State): UiNode?
  local key = if state.isMissing then "missing" elseif #state.accounts == 0 then "empty" else nil

  return if key and state.at
    then label.value(noctalia.tr(`trouble.{key}`), { key = "notice", maxWidth = WIDTH, maxLines = 3 })
    else nil
end

local function cards(state: account.State, width: number, now: number): { UiNode }
  local nodes: { UiNode } = {}

  for i, one in state.accounts do
    nodes[i] = card.draw(one, i, width, now)
  end

  return nodes
end

-- More accounts than the screen has room for scroll below the header.
local function fitted(children: { UiNode }, state: account.State?, now: number): UiNode
  local node = ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, children)
  local most = screen.size(style.uiScale()).height - LEAVES

  if state == nil or measure.height(node) <= most then
    return node
  end

  local inset = tokens.SCROLL_INSET.x -- the scroll keeps it at its sides, so it starts further left
  local inner = cards(state, WIDTH - tokens.SCROLL_GUTTER, now)

  return ui.column({ key = "panel", height = most, gap = style.GAP.block, align = "stretch" }, {
    children[1],
    ui.column({ key = "room", width = WIDTH + 2 * inset, flexGrow = 1, align = "stretch", translateX = -inset }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.block, align = "stretch" }, inner),
    }),
  })
end

local function draw()
  if not isOpen then
    return
  end

  local state: account.State? = mirror.get(keys.STATE)
  local now = noctalia.nowMs() // 1000
  drawnAt = now // 60
  local children: { UiNode } = { top(state, now) }

  if state then
    table.insert(children, notice(state) :: any)
    table.move(cards(state, WIDTH, now), 1, #state.accounts, #children + 1, children)
  end

  panel.render(fitted(children, state, now))
end

function onOpen()
  isOpen = true
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  draw()
end

function onClose()
  isOpen = false
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onExit()
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onConfigChanged()
  style.follow()
  draw()
end

function update()
  if noctalia.nowMs() // 60000 ~= drawnAt then
    draw()
  end
end

mirror.watch(keys.STATE, draw)
