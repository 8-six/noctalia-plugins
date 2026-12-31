--!strict
-- [[panel]] The headphones in use: charge, noise control and settings, with pages for the equalizer, the buttons and
-- the rest.

local band = require("./panel/band.luau")
local client = require("./lib/client.luau")
local equalizerPage = require("./panel/equalizer.luau")
local header = require("./shared/header.luau")
local headset = require("./lib/headset.luau")
local keys = require("./lib/keys.luau")
local keysPage = require("./panel/keys.luau")
local lit = require("./shared/lit.luau")
local morePage = require("./panel/more.luau")
local noise = require("./panel/noise.luau")
local notice = require("./panel/notice.luau")
local outside = require("./panel/outside.luau")
local rooms = require("./panel/room.luau")
local segments = require("./ui/segments.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")
local tiles = require("./panel/tiles.luau")
local tokens = require("./shared/tokens.luau")
local views = require("./panel/view.luau")

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local FULL_TURN, TURN_MS = 360, 1000
local MAX_FRAME_MS = 64 -- a long frame is a pause, not a jump
local PAGES: { views.Page } = { "main", "equalizer", "keys", "more" }

local isOpen = false
local page: views.Page = "main"
local chosen: string? = nil -- the address the user picked among several
local question: views.Setting? = nil -- a setting that restarts the headphones and waits for a yes
local dragged: views.Setting? = nil -- what the panel shows in place of what the headphones have
local hasCopied = false
local turn = 0 -- of the spinner, in degrees
local isHeld = false -- a slider is still under the pointer

local draw: () -> ()

local function show(wanted: views.Page)
  page, question, dragged, isHeld, hasCopied = wanted, nil, nil, false, false
  draw()
end

local function change(current: headset.Headset, key: string, value: any)
  if headset.needsRestart(current, key) then
    -- The control already moved, and the host only puts it back when it was drawn with the new value.
    question = { key = key, value = value }
    dragged = question
    draw()
  else
    client.set(current.address, key, value)
  end
end

local function answer(current: headset.Headset, isYes: boolean)
  local asked = question
  question, dragged = nil, nil

  if asked and isYes then
    client.set(current.address, asked.key, asked.value)
    page = "main"
  end

  draw()
end

local function viewOf(current: headset.Headset, width: number): views.View
  return {
    current = current,
    width = width,
    dragged = dragged,
    change = function(key, value)
      change(current, key, value)
    end,
    drag = function(key, value)
      dragged, isHeld = { key = key, value = value }, true
      draw()
    end,
    drop = function()
      isHeld = false

      -- The new value stays on screen until the service has it.
      if dragged then
        change(current, dragged.key, dragged.value)
      end
    end,
    show = show,
    hasCopied = hasCopied,
    copy = function(report)
      hasCopied = noctalia.copyToClipboard(report, "text/plain")
      draw()
    end,
  }
end

local function notices(current: headset.Headset, refused: string?, width: number): UiNode?
  if question then
    return notice.draw({
      key = "question",
      glyph = "refresh",
      title = noctalia.tr("confirm.title"),
      detail = noctalia.tr("confirm.detail", { setting = noctalia.tr(`setting.{question.key}`) }),
      buttons = {
        {
          key = "no",
          label = noctalia.tr("confirm.no"),
          isMain = false,
          onClick = function()
            answer(current, false)
          end,
        },
        {
          key = "yes",
          label = noctalia.tr("confirm.yes"),
          isMain = true,
          onClick = function()
            answer(current, true)
          end,
        },
      },
    }, width)
  end

  if refused then
    local reason = if refused == "release" or refused == "resume" then `refused.{refused}` else "refused"

    return notice.draw({
      key = "refused",
      glyph = "alert-circle",
      isError = true,
      title = noctalia.tr(`{reason}.title`),
      detail = noctalia.tr(`{reason}.detail`),
    }, width)
  end

  return nil
end

-- Two pairs can be connected at once.
local function switcher(list: { headset.Headset }, current: headset.Headset, width: number): UiNode
  local options: { segments.Option } = {}

  for i, other in list do
    local _, model = headset.brandAndModel(other.name)
    options[i] = { value = other.address, label = model }
  end

  return segments.draw({
    key = "switcher",
    options = options,
    picked = current.address,
    columns = 2,
    width = width,
    onPick = function(address)
      chosen = address
      show("main")
    end,
  })
end

local function top(current: headset.Headset, width: number): UiNode
  local brand, model = headset.brandAndModel(current.name)

  if current.status ~= "ready" then
    return header.home(model, `{brand} · {text.status(current)}`, width, {})
  end

  -- That it is connected goes without saying: its controls are below.
  return header.home(model, brand, width, {
    header.button("release", "device-mobile", noctalia.tr("action.release"), function()
      client.release(current.address)
    end),
  })
end

local function mainPage(view: views.View, here: { headset.Headset }): { UiNode }
  local current = view.current
  local cards: { UiNode } = {}

  local function add(card: UiNode?)
    if card then
      table.insert(cards, card)
    end
  end

  if #here > 1 then
    add(switcher(here, current, view.width))
  end

  add(top(current, view.width))
  add(band.draw(current.state.battery, view.width))

  if current.status ~= "ready" then
    add(outside.status(current, view.width, function()
      client.resume(current.address)
    end))

    return cards
  end

  add(noise.draw(view))
  add(tiles.draw(view))

  return cards
end

local function cards(view: views.View, here: { headset.Headset }, refused: string?): { UiNode }
  local list: { UiNode }

  if page == "equalizer" then
    list = equalizerPage.draw(view)
  elseif page == "keys" then
    list = keysPage.draw(view)
  elseif page == "more" then
    list = morePage.draw(view)
  else
    list = mainPage(view, here)
  end

  local said = notices(view.current, refused, view.width)

  if said then
    local above = if page == "main" and #here > 1 then 2 else 1
    table.insert(list, above + 1, said)
  end

  return list
end

-- As tall as what it shows or, on a screen too short for that, a page that scrolls.
local function content(current: headset.Headset, here: { headset.Headset }, refused: string?): UiNode
  local height = rooms.scrollHeight(page, current, question ~= nil or refused ~= nil)

  if height == nil then
    return ui.column(
      { key = page, gap = style.GAP.block, align = "stretch" },
      cards(viewOf(current, WIDTH), here, refused)
    )
  end

  local inset = tokens.SCROLL_INSET.x

  return ui.column({
    key = `{page}:scrolling`,
    width = WIDTH + 2 * inset,
    height = height,
    align = "stretch",
    translateX = -inset,
  }, {
    ui.scroll(
      { key = "page", flexGrow = 1, gap = style.GAP.block, align = "stretch" },
      cards(viewOf(current, WIDTH - tokens.SCROLL_GUTTER), here, refused)
    ),
  })
end

function draw()
  if not isOpen then
    return
  end

  local snapshot = client.snapshot()
  local current = headset.pick(snapshot.headsets, chosen)
  panel.setNeedsFrameTick(snapshot.program == "installing" and style.motionSpeed() > 0)

  -- Without the controls there is nothing to set or to ask.
  if current == nil or current.status ~= "ready" then
    page, question, dragged = "main", nil, nil
  end

  panel.render(
    if current
      then content(current, headset.here(snapshot.headsets), snapshot.refused)
      else ui.column(
        { key = "outside", gap = style.GAP.block, align = "stretch" },
        outside.page(snapshot, turn, WIDTH)
      )
  )
end

-- The service has the value that was let go, or the headphones have another one.
local function onSnapshot()
  if question == nil and not isHeld then
    dragged = nil
  end

  draw()
end

-- `noctalia msg panel-open 8-six/headphones:panel equalizer` starts on that page.
function onOpen(context: string?)
  local wanted = table.find(PAGES :: { string }, context or "")
  isOpen, page = true, if wanted then PAGES[wanted] else "main"
  question, dragged, isHeld, hasCopied = nil, nil, false, false
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  draw()
end

function onClose()
  isOpen = false
  panel.setNeedsFrameTick(false)
  noctalia.state.set(keys.PANEL_OPEN, false)
end

function onExit()
  noctalia.state.set(keys.PANEL_OPEN, false)
end

-- What the arrow of a page does, or the "no" of a question.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and (question or page ~= "main") then
    show(if question then page else "main")
  end
end

function onFrameTick(deltaMs: string)
  local passed = math.min(tonumber(deltaMs) or 0, MAX_FRAME_MS) * style.motionSpeed()
  turn = (turn + passed * FULL_TURN / TURN_MS) % FULL_TURN
  draw()
end

function onConfigChanged()
  style.follow()
  draw()
end

lit.start(draw)
noctalia.state.watch(keys.SNAPSHOT, onSnapshot)
