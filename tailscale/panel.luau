--!strict
-- [[panel]] The tailnet as blocks, and a page with the choices of Tailscale.

local blocked = require("./panel/blocked.luau")
local choices = require("./panel/choices.luau")
local client = require("./lib/client.luau")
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
local views = require("./panel/view.luau")

local NOTICE_HEIGHT = 86 -- with the gap below it
local WIDTH = 400 - 2 * tokens.PANEL_PADDING -- of the manifest

local isOpen = false
local page: views.Page? = nil
local query = ""
local selected: string? = nil
local copied: string? = nil

local draw: () -> ()

local handlers: views.Handlers = {
  send = client.send,
  select = function(id)
    selected = id
    draw()
  end,
  show = function(shown)
    page, query = shown, ""
    draw()
  end,
  search = function(letters)
    query = letters
    draw()
  end,
  copy = function(words)
    copied = if noctalia.copyToClipboard(words, "text/plain;charset=utf-8") then words else nil
    draw()
  end,
}

local function content(current: network.Network): { UiNode }
  local warning = notice.of(current, WIDTH)
  local height = screen.size(style.uiScale()).height
  local view: views.View = {
    network = current,
    width = WIDTH,
    height = if warning then height - style.text(NOTICE_HEIGHT) else height,
    selected = selected,
    page = page,
    query = query,
    copied = copied,
    handlers = handlers,
  }

  local children: { UiNode }

  if blocked.has(current.state) then
    children = { header.home("Tailscale", current.tailnet, WIDTH, {}), blocked.draw(view) }
  elseif page == "choices" and current.prefs then
    children = choices.page(view, current.prefs)
  else
    children = tiles.draw(view)

    if current.state == "running" and #current.devices == 0 and page == nil then
      table.insert(children, blocked.alone(WIDTH))
    end
  end

  if warning then
    table.insert(children, 2, warning)
  end

  return children
end

function draw()
  if isOpen then
    local current = client.network() or network.empty("starting")
    panel.render(ui.column({ key = "panel", gap = style.GAP.block, align = "stretch" }, content(current)))
  end
end

function onOpen()
  isOpen, page, query, selected, copied = true, nil, "", nil, nil
  noctalia.state.set(keys.PANEL_OPEN, true)
  style.follow()
  lit.clear()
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
    handlers.show(nil)
  end
end

lit.start(draw)
mirror.watch(keys.NETWORK, draw)
