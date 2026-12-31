--!strict
-- [[panel]] The tailnet as blocks, and a page with the choices of Tailscale.

local accounts = require("./panel/accounts.luau")
local blocked = require("./panel/blocked.luau")
local choices = require("./panel/choices.luau")
local client = require("./lib/client.luau")
local files = require("./lib/files.luau")
local header = require("./shared/header.luau")
local keys = require("./lib/keys.luau")
local lit = require("./shared/lit.luau")
local mirror = require("./shared/mirror.luau")
local network = require("./lib/network.luau")
local notice = require("./panel/notice.luau")
local screen = require("./shared/screen.luau")
local style = require("./ui/style.luau")
local tiles = require("./panel/tiles.luau")
local tokens = require("./shared/tokens.luau")
local transfer = require("./panel/transfer.luau")
local views = require("./panel/view.luau")

local NOTICE_HEIGHT, TRANSFER_HEIGHT = 120, 68 -- with the gap below it
local WISH_MS = 3000
local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest

local isOpen = false
local page: views.Page? = nil
local query = ""
local selected: string? = nil
local copied: string? = nil
local folder = ""
local found: { files.File }? = nil

local draw: () -> ()

local function downloads(): string
  local home = noctalia.expandPath("~")
  local config = noctalia.getenv("XDG_CONFIG_HOME") or `{home}/.config`
  local settings = `{config}/user-dirs.dirs`
  local text = if noctalia.fileExists(settings) then noctalia.readFile(settings) else nil
  local chosen = files.downloads(text or "", home) or `{home}/Downloads`

  return if noctalia.fileExists(chosen) then chosen else home
end

local function browse(shown: string)
  folder, query = shown, ""
  found = files.list(folder, "")
end

local handlers: views.Handlers = {
  send = function(op, value)
    client.send(op, value)
  end,
  select = function(id)
    selected = id
    draw()
  end,
  show = function(shown)
    page, query = shown, ""

    if shown == "files" then
      browse(if folder == "" then downloads() else folder)
    end

    draw()
  end,
  search = function(letters)
    query = letters

    if page == "files" then
      found = files.list(folder, letters)
    end

    draw()
  end,
  copy = function(words)
    copied = if noctalia.copyToClipboard(words, "text/plain;charset=utf-8") then words else nil
    draw()
  end,
  browse = function(shown)
    browse(shown)
    draw()
  end,
  sendFile = function(path)
    local current = client.network()
    local device = if current then network.find(current, selected) else nil

    if device then
      client.send("send", device.address, path)
    end

    page = "device"
    draw()
  end,
}

local function content(current: network.Network): { UiNode }
  local view: views.View = {
    network = current,
    width = WIDTH,
    height = screen.size(style.uiScale()).height,
    selected = selected,
    page = page,
    query = query,
    copied = copied,
    folder = folder,
    files = found,
    handlers = handlers,
  }

  local sending = if current.transfer then transfer.draw(view, current.transfer) else nil
  local warning = notice.of(view)
  view.height -= (if warning then style.text(NOTICE_HEIGHT) else 0) + (if sending
    then style.text(TRANSFER_HEIGHT)
    else 0)

  local children: { UiNode }

  if blocked.has(current.state) then
    children = { header.home("Tailscale", current.tailnet, WIDTH, {}), blocked.draw(view) }
    table.insert(children, if #current.accounts > 1 then accounts.draw(view) else nil :: any)
  elseif page == "choices" and current.prefs then
    children = choices.page(view, current.prefs)
  else
    children = tiles.draw(view)

    if current.state == "running" and #current.devices == 0 and page == nil then
      table.insert(children, blocked.alone(WIDTH))
    end
  end

  for _, urgent in { sending, warning } :: { UiNode } do
    table.insert(children, 2, urgent)
  end

  return children
end

function draw()
  if isOpen then
    local current = client.network() or network.empty("starting")
    panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, content(current)))
  end
end

-- From the launcher. A new panel has the wish of the last seconds, and an open one gets it here.
local function follow(view: client.View?)
  if view and noctalia.nowMs() - view.t < WISH_MS then
    selected, page = view.device, "device"
    draw()
  end
end

function onOpen()
  isOpen, page, query, selected, copied = true, nil, "", nil, nil
  folder, found = "", nil
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
  follow(noctalia.state.get(keys.PANEL_VIEW))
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

-- What the arrow of a page does.
function onKey(_chord: string, isPressed: boolean)
  if isPressed and page then
    handlers.show(if page == "files" then "device" else nil)
  end
end

lit.start(draw)
mirror.watch(keys.NETWORK, draw)
noctalia.state.watch(keys.PANEL_VIEW, follow)
