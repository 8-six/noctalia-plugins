--!strict
-- [[panel]] The room: closed, at work or open, and the pages with all browsers and with the tools.

local client = require("./lib/client.luau")
local closed = require("./panel/closed.luau")
local files = require("./lib/files.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local label = require("./shared/label.luau")
local lit = require("./shared/lit.luau")
local mirror = require("./shared/mirror.luau")
local notice = require("./panel/notice.luau")
local open = require("./panel/open.luau")
local room = require("./lib/room.luau")
local screen = require("./shared/screen.luau")
local style = require("./ui/style.luau")
local tokens = require("./shared/tokens.luau")
local tools = require("./panel/tools.luau")
local views = require("./panel/view.luau")
local working = require("./panel/working.luau")

local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest
local TURN_MS, MAX_FRAME_MS = 1200, 64
local INSTALL = "https://podman.io/docs/installation"

local isOpen = false
local page: views.Page? = nil
local picked: string? = nil
local isConfirming = false
local forgetting: string? = nil
local copied: views.Copy? = nil
local angle = 0

local draw: () -> ()

-- The passwords stay in the folder of the plugin: only a click reads them, and only the clipboard gets them.
local function words(what: views.Copy, current: room.Room): string?
  local link = if current.record then current.record.shared else nil

  if what == "link" then
    return link
  end

  local found = files.passwords()

  if what == "admin" then
    return if found then found.admin else nil
  end

  local own = noctalia.getConfig("invite_message")
  local template = if type(own) == "string" and own ~= "" then own else noctalia.tr("invite.message")

  return if link then room.invitation(template, link, if found then found.guest else nil) else nil
end

local handlers: views.Handlers = {
  send = client.send,
  show = function(shown)
    page, isConfirming, forgetting = shown, false, nil

    if shown == "tools" then
      client.send("check")
    end

    draw()
  end,
  pick = function(image)
    picked = image
    draw()
  end,
  confirm = function(isAsked)
    isConfirming = isAsked
    draw()
  end,
  copy = function(what)
    local current = client.room()
    local content = if current then words(what, current) else nil
    copied = if content and noctalia.copyToClipboard(content, "text/plain;charset=utf-8") then what else nil
    draw()
  end,
  askForget = function(image)
    forgetting = image
    draw()
  end,
}

local function missing(): UiNode
  local width = style.inside(WIDTH)

  return style.card("missing", {
    label.value(noctalia.tr("missing.title"), { key = "title", fontWeight = "semibold", maxWidth = width }),
    label.quiet(noctalia.tr("missing.detail"), { key = "detail", maxWidth = width, maxLines = 3 }),
    ui.button({
      key = "install",
      glyph = "external-link",
      text = noctalia.tr("missing.button"),
      variant = "outline",
      controlSize = "sm",
      contentAlign = "center",
      onClick = function()
        noctalia.runAsync({ "xdg-open", INSTALL })
      end,
    }),
  })
end

local function body(view: views.View): { UiNode }
  local state = view.room.state

  if view.room.work then
    return working.draw(view)
  elseif view.page == "browsers" then
    return closed.page(view)
  elseif view.page == "tools" then
    return tools.draw(view)
  elseif state == "missing" then
    return { missing() }
  elseif state == "on" then
    return open.draw(view)
  end

  return if state == "off" then closed.draw(view) else {}
end

local function top(view: views.View): UiNode
  local shown = if view.room.work then nil else view.page

  if shown then
    return header.page(noctalia.tr(`{shown}.title`), function()
      handlers.show(nil)
    end)
  end

  local buttons: { UiNode } = {}

  if view.room.work == nil and (view.room.state == "on" or view.room.state == "off") then
    table.insert(
      buttons,
      header.button("tools", "settings", noctalia.tr("tools.title"), function()
        handlers.show("tools")
      end)
    )
  end

  return header.home(noctalia.tr("title"), noctalia.tr("subtitle"), WIDTH, buttons)
end

function draw()
  if not isOpen then
    return
  end

  local current = client.room() or room.empty("starting")
  local view: views.View = {
    room = current,
    width = WIDTH,
    height = screen.size(style.uiScale()).height,
    page = page,
    picked = picked or current.image,
    isConfirming = isConfirming and (style.config().confirmsClose == "always" or #(current.people or {}) > 0),
    forgetting = forgetting,
    copied = copied,
    angle = angle,
    handlers = handlers,
  }
  local children = { top(view) }

  if current.problem and current.work == nil then
    table.insert(children, notice.draw(view, current.problem))
  end

  table.move(body(view), 1, 100, #children + 1, children)
  panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, children))
  panel.setNeedsFrameTick(current.work ~= nil and style.motionSpeed() > 0)
end

function onFrameTick(deltaMs: string)
  local step = math.min(tonumber(deltaMs) or 0, MAX_FRAME_MS) * style.motionSpeed()
  angle = (angle + step * 360 / TURN_MS) % 360
  draw()
end

function onOpen()
  isOpen, page, picked, isConfirming, forgetting, copied = true, nil, nil, false, nil, nil
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  draw()
end

local function leave()
  isOpen = false
  panel.setNeedsFrameTick(false)
  noctalia.state.set(keys.PANEL_OPEN, false)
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

-- What the arrow of a page does.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and page then
    handlers.show(nil)
  end
end

lit.start(draw)
mirror.watch(keys.ROOM, draw)
