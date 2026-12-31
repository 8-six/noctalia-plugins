--!strict
-- One device: its line in a list, and what there is to know and to do about it.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local network = require("../lib/network.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local FACT, COPY, RADIUS = 24, 14, 5
local NAME = 90 -- of a fact

local GLYPH = 16

local M = {}

function M.color(device: network.Device): string
  if not device.isOnline then
    return "on_surface_variant"
  end

  return if device.path == "relay" then "secondary" else style.ON
end

local function fact(view: views.View, key: string, value: string, canCopy: boolean, width: number): UiNode
  local isCopied = view.copied == value
  local taken = style.text(NAME) + (if canCopy then COPY + style.GAP.icon else 0)
  local children = {
    label.quiet(noctalia.tr(`device.{key}`), { key = "name" }),
    ui.spacer({ key = "room", flexGrow = 1 }),
    label.quiet(value, { key = "value", color = "on_surface", maxWidth = width - taken }),
  }

  if not canCopy then
    return ui.row({ key = key, width = width, height = style.text(FACT), align = "center" }, children)
  end

  table.insert(
    children,
    ui.glyph({
      key = "copy",
      name = if isCopied then "check" else "copy",
      size = COPY,
      color = if isCopied then style.ON else "on_surface_variant",
    })
  )

  return lit.on(
    `copy:{key}`,
    ui.row({
      key = key,
      width = width,
      height = style.text(FACT),
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      align = "center",
      tooltip = noctalia.tr("copy"),
      onClick = function()
        view.handlers.copy(value)
      end,
    }, children)
  )
end

local function button(key: string, glyph: string, words: string, isEnabled: boolean, onClick: () -> ()): UiNode
  return ui.button({
    key = key,
    glyph = glyph,
    text = words,
    variant = "outline",
    controlSize = "sm",
    fontSize = style.TYPE.dense,
    enabled = isEnabled,
    flexGrow = 1,
    onClick = onClick,
  })
end

local function buttons(device: network.Device, view: views.View, width: number): UiNode
  local ping = view.network.pings[device.id]
  local first = {
    button("ping", "activity-heartbeat", "Ping", ping == nil or not ping.isRunning, function()
      view.handlers.send("ping", device.address)
    end),
    button("ssh", "terminal-2", "SSH", true, function()
      view.handlers.send("ssh", device.address)
    end),
  }

  if device.takesFiles then
    local isFree = view.network.transfer == nil or view.network.transfer.isSent
    table.insert(
      first,
      button("send", "send", noctalia.tr("send.button"), isFree, function()
        view.handlers.show("files")
      end)
    )
  end

  local children: { UiNode } = { ui.row({ key = "buttons", gap = style.GAP.icon }, first) }

  if device.canExit then
    local words = noctalia.tr(if device.isExit then "exit.leave" else "exit.use")
    local exit = button("exit", "door-exit", words, view.network.busy == nil, function()
      view.handlers.send("exit", if device.isExit then "" else device.address)
    end)
    table.insert(children, ui.row({ key = "exit" }, { exit }))
  end

  return ui.column({ key = "actions", width = width, gap = style.GAP.icon, align = "stretch" }, children)
end

function M.details(device: network.Device, view: views.View, width: number): UiNode
  local ping = view.network.pings[device.id]
  local children = {
    fact(view, "address", device.address, true, width),
    fact(view, "dns", device.dnsName, true, width),
    fact(view, "path", if ping then text.ping(ping) else text.connection(device), false, width),
  }

  if #device.routes > 0 then
    table.insert(children, fact(view, "routes", table.concat(device.routes, ", "), false, width))
  end

  if device.isOnline then
    table.insert(children, ui.box({ key = "space", height = style.GAP.icon }))
    table.insert(children, buttons(device, view, width))
  end

  return ui.column({ key = `{device.id}:details`, width = width, align = "start" }, children)
end

-- Its line in a list, which opens its page.
local function row(device: network.Device, view: views.View, width: number): UiNode
  return rows.draw({
    id = device.id,
    mark = ui.glyph({
      key = "mark",
      name = text.glyph(device),
      size = GLYPH,
      color = if device.isExit then "primary" else M.color(device),
    }),
    name = device.name,
    value = if device.isExit then noctalia.tr("exit.short") else text.path(device),
    valueColor = if device.isExit then "primary" else nil,
    isFaint = not device.isOnline,
    onClick = function()
      view.handlers.select(device.id)
      view.handlers.show("device")
    end,
  }, width)
end

function M.list(devices: { network.Device }, view: views.View, width: number, maxRows: number): UiNode
  local room = rows.room(width, #devices, maxRows)
  local children: { UiNode } = {}

  for i, device in devices do
    children[i] = row(device, view, room)
  end

  return rows.list(children, width, #devices, maxRows)
end

return table.freeze(M)
