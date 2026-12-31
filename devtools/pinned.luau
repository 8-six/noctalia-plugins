--!strict
-- [[panel]] The capture in a narrow panel that stays open beside the browser.

local capture = require("./panel/capture.luau")
local client = require("./lib/client.luau")
local detail = require("./panel/detail.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local kit = require("./ui/kit.luau")
local lit = require("./shared/lit.luau")
local mirror = require("./shared/mirror.luau")
local states = require("./panel/state.luau")
local style = require("./ui/style.luau")
local tableOf = require("./panel/table.luau")
local text = require("./ui/text.luau")
local tokens = require("./shared/tokens.luau")
local views = require("./panel/view.luau")

local WIDTH, HEIGHT = 428 - 2 * tokens.PANEL_PADDING, 640 - 2 * tokens.PANEL_PADDING -- of the manifest
local LIST_SHARE = 0.5

local isOpen = false
local state = states.new()

local draw: () -> ()

local function update(change: (views.State) -> ())
  change(state)
  draw()
end

local function openPanel()
  noctalia.togglePanel(keys.PANEL_ID)
end

function draw()
  if not isOpen then
    return
  end

  local session = client.session()
  local view: views.View = {
    session = session,
    flows = client.flows(),
    state = state,
    width = WIDTH,
    height = HEIGHT,
    send = client.send,
    update = update,
    show = openPanel,
    openTool = openPanel,
  }
  local width = style.inside(WIDTH)
  local room = HEIGHT - 2 * tokens.CONTROL.sm - 3 * style.GAP.block - 4 * style.GAP.card
  local list = math.floor(room * LIST_SHARE)

  panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, {
    header.home(noctalia.tr("pages.capture"), text.capture(session), WIDTH, {
      header.button("panel", "arrows-maximize", noctalia.tr("header.panel"), openPanel),
      header.button("close", "x", noctalia.tr("header.close"), panel.close),
    }),
    kit.row("bar", { capture.filter(view), capture.record(view, true) }),
    style.card("list", { tableOf.draw(view, width, list) }),
    style.card("one", { detail.draw(view, width, room - list, nil) }),
  }))
end

function onOpen()
  isOpen = true
  noctalia.state.set(keys.PINNED_OPEN, true)
  style.follow()
  lit.clear()
  states.forget()
  states.follow(state, draw)
  draw()
end

local function leave()
  isOpen = false
  noctalia.state.set(keys.PINNED_OPEN, false)
end

function onClose()
  leave()
end

function onExit()
  leave()
end

function onConfigChanged()
  style.follow()
  draw()
end

lit.start(draw)
mirror.watch(keys.SESSION, function()
  if isOpen then
    states.follow(state, draw)
    draw()
  end
end)
mirror.watch(keys.FLOWS, draw)
