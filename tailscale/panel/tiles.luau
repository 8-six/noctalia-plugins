--!strict
-- Blocks as in a control center. What is on has a color, and a block opens a page of its own.

local all = require("./all.luau")
local chart = require("./chart.luau")
local device = require("./device.luau")
local exits = require("./exits.luau")
local files = require("./files.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local link = require("../shared/link.luau")
local lit = require("../shared/lit.luau")
local network = require("../lib/network.luau")
local power = require("./power.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

type Tile = {
  key: string,
  glyph: string,
  title: string,
  detail: string,
  isOn: boolean,
  isBroken: boolean?,
  onClick: () -> (),
}

local GAP = style.GAP.block
local TILE_HEIGHT, PADDING = 104, 12
local GLYPH_BOX, GLYPH = 34, 18
local TRAFFIC_HEIGHT, NUMBERS = 84, 110
local LIST_ABOVE, TRAFFIC_ROOM = 272, 94 -- what the panel has besides the list, and what the traffic adds
local MIN_ROWS = 3
local PAGE_ABOVE = 170 -- what a page has besides its list
local MOST_ROWS = 14

local M = {}

local function tile(found: Tile, width: number): UiNode
  local on = if found.isOn then style.block(if found.isBroken then "error" else "primary") else nil
  local ink = if on then on.ink else "on_surface"
  local mark = if on then on.mark else "on_surface"
  local room = width - 2 * PADDING

  local node = ui.column({
    key = found.key,
    width = width,
    height = style.text(TILE_HEIGHT),
    padding = PADDING,
    radius = style.radius(style.RADIUS.xl),
    fill = if on then on.fill else style.cardFill(),
    border = if on then on.border else style.border(),
    justify = "space_between",
    align = "start",
    onClick = found.onClick,
  }, {
    ui.column({
      key = "mark",
      width = GLYPH_BOX,
      height = GLYPH_BOX,
      radius = style.round(GLYPH_BOX),
      fill = `{mark}/0.14`,
      align = "center",
      justify = "center",
    }, { ui.glyph({ name = found.glyph, size = GLYPH, color = mark }) }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(found.title, { key = "title", color = ink, fontWeight = "semibold", maxWidth = room }),
      label.quiet(found.detail, {
        key = "detail",
        color = if on then `{ink}/0.8` else nil,
        maxWidth = room,
      }),
    }),
  })

  return lit.on(found.key, node, if on then { fill = on.lit } else style.cardLit())
end

local function switches(view: views.View): UiNode
  local current = view.network
  local width = (view.width - GAP) / 2
  local exit = network.exit(current)
  local isRunning = current.state == "running"
  local me = current.me
  local address = if isRunning and me then me.address else noctalia.tr("tiles.off")
  local isComing = current.busy == "up" or current.state == "starting"

  local children = {
    tile({
      key = "connection",
      glyph = "grid-dots",
      title = text.state(current),
      detail = if isComing then current.tailnet else address,
      isOn = power.isOn(current),
      onClick = function()
        power.toggle(view)
      end,
    }, width),
    tile({
      key = "exit",
      glyph = "world",
      title = noctalia.tr("exit.title"),
      detail = if isRunning then text.exit(current) else noctalia.tr("exit.none"),
      isOn = isRunning and exit ~= nil,
      isBroken = exit ~= nil and not exit.isOnline,
      onClick = function()
        if isRunning then
          view.handlers.show("exits")
        end
      end,
    }, width),
  }

  return ui.row({ key = "switches", gap = GAP }, children)
end

local function traffic(view: views.View): UiNode
  local current = view.network
  local room = view.width - 2 * PADDING - NUMBERS

  local function speed(key: string, glyph: string, color: string, bytes: number): UiNode
    return ui.row({ key = key, gap = style.GAP.icon, align = "center" }, {
      ui.glyph({ key = "glyph", name = glyph, size = 15, color = color }),
      label.value(text.speed(bytes), { key = "speed", fontWeight = "semibold" }),
    })
  end

  return ui.row({
    key = "traffic",
    width = view.width,
    height = style.text(TRAFFIC_HEIGHT),
    paddingH = PADDING,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    border = style.border(),
    align = "center",
  }, {
    ui.column({ key = "numbers", width = NUMBERS, gap = style.GAP.icon, align = "start" }, {
      label.quiet(noctalia.tr("traffic"), { key = "title" }),
      speed("received", "arrow-down", "primary", current.received),
      speed("sent", "arrow-up", "tertiary", current.sent),
    }),
    chart.draw(current, room, TRAFFIC_HEIGHT - 2 * PADDING),
  })
end

-- As many as the user wants and the screen has room for.
local function mostDevices(view: views.View, config: style.Config): number
  local above = LIST_ABOVE + (if config.showsTraffic then TRAFFIC_ROOM else 0)
  local room = (view.height - style.text(above)) // style.text(rows.HEIGHT)

  return math.min(config.shownDevices, math.max(MIN_ROWS, room))
end

local function devices(view: views.View, list: { network.Device }): UiNode
  local width = style.inside(view.width)
  local children = {
    ui.row({ key = "title", gap = style.GAP.icon, align = "center" }, {
      label.value(noctalia.tr("devices.title"), { key = "words", fontWeight = "semibold" }),
      label.quiet(text.online(view.network.devices), { key = "count" }),
      ui.spacer({ key = "room", flexGrow = 1 }),
      link.draw("all", noctalia.tr("devices.all"), function()
        view.handlers.show("devices")
      end),
    }),
  }

  if #list > 0 then
    table.insert(children, device.list(list, view, width, #list))
  end

  return style.card("devices", children, style.GAP.icon)
end

local function maxRows(view: views.View): number
  return math.clamp((view.height - PAGE_ABOVE) // style.text(rows.HEIGHT), 4, MOST_ROWS)
end

local function page(view: views.View, name: string, content: UiNode, back: views.Page?): { UiNode }
  return {
    header.page(name, function()
      view.handlers.show(back)
    end),
    style.card("content", { content }),
  }
end

-- With the button of the choices, once Tailscale has told them.
local function top(view: views.View): UiNode
  local buttons: { UiNode } = {}

  if view.network.prefs then
    table.insert(
      buttons,
      header.button("choices", "settings", noctalia.tr("choices.title"), function()
        view.handlers.show("choices")
      end)
    )
  end

  return header.home("Tailscale", view.network.tailnet, view.width, buttons)
end

-- nil for the first one.
local function pageOf(view: views.View): { UiNode }?
  local current = view.network
  local width = style.inside(view.width)
  local selected = network.find(current, view.selected)

  if view.page == "exits" then
    return page(view, noctalia.tr("exit.title"), exits.choices(view, width, maxRows(view)))
  elseif view.page == "devices" then
    return page(view, noctalia.tr("devices.title"), all.draw(view, width, maxRows(view)))
  elseif view.page == "files" and selected then
    local name = noctalia.tr("send.title", { name = selected.name })

    return page(view, name, files.draw(view, width, maxRows(view)), "device")
  elseif view.page == "device" and selected then
    return page(view, selected.name, device.details(selected, view, width))
  end

  return nil
end

function M.draw(view: views.View): { UiNode }
  local current = view.network
  local isRunning = current.state == "running"
  local shown = if isRunning then pageOf(view) else nil

  if shown then
    return shown
  end

  local children = { top(view), switches(view) }

  if isRunning then
    local config = style.config()
    local first = network.first(current.devices, config.pinned, mostDevices(view, config), config.showsOffline)

    if config.showsTraffic then
      table.insert(children, traffic(view))
    end

    if #current.devices > 0 then
      table.insert(children, devices(view, first))
    end
  end

  return children
end

return table.freeze(M)
