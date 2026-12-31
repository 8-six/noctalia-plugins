--!strict
-- [[launcher_provider]] "ts": connect, choose an exit node or an account, and reach a device.

local client = require("./lib/client.luau")
local network = require("./lib/network.luau")
local text = require("./ui/text.luau")

type Action = { op: client.Op, value: string?, title: string, subtitle: string, glyph: string }

local STATUS = "status"
local FIRST_SCORE = 100
local SSH = "SSH"

local function add(list: { Action }, op: client.Op, value: string?, title: string, subtitle: string, glyph: string)
  table.insert(list, { op = op, value = value, title = title, subtitle = subtitle, glyph = glyph })
end

local function addExits(list: { Action }, current: network.Network)
  local chosen = network.exit(current)

  if chosen then
    add(list, "exit", "", noctalia.tr("exit.leave"), text.exitName(chosen), "door-exit")
  end

  for _, device in current.exits do
    if device.isOnline and not device.isExit then
      add(list, "exit", device.address, noctalia.tr("launcher.exit", { name = text.exitName(device) }), "", "world")
    end
  end
end

local function addDevices(list: { Action }, current: network.Network)
  for _, device in current.devices do
    if device.isOnline then
      add(list, "ssh", device.address, `{SSH} {device.name}`, device.address, "terminal-2")
    end
  end
end

-- In the order they have without a search.
local function actionsOf(current: network.Network): { Action }
  local list: { Action } = {}

  if current.state == "running" then
    addExits(list, current)
    add(list, "down", nil, noctalia.tr("launcher.down"), current.tailnet, "plug-connected-x")
    addDevices(list, current)
  elseif current.state == "stopped" then
    add(list, "up", nil, noctalia.tr("launcher.up"), current.tailnet, "plug-connected")
  elseif current.state == "login" then
    add(list, "login", nil, noctalia.tr("blocked.login.button"), noctalia.tr("blocked.login.title"), "user")
  end

  for _, account in current.accounts do
    if not account.isSelected then
      local title = noctalia.tr("launcher.account", { name = account.name })
      add(list, "switch", account.id, title, account.tailnet, "user")
    end
  end

  return list
end

local function results(typed: string): { LauncherResult }
  local current = client.network() or network.empty("starting")
  local wanted = noctalia.string.trim(typed)
  local list: { LauncherResult } = {}

  if wanted == "" then
    table.insert(list, {
      id = STATUS,
      title = text.state(current),
      subtitle = if current.state == "running" then text.online(current.devices) else current.tailnet,
      glyph = "grid-dots",
      score = FIRST_SCORE + 1,
    })
  end

  -- A device opens on its page in the panel, where its files, its address and the rest are.
  for _, device in if current.state == "running" then current.devices else {} do
    local score = if wanted == "" then nil else noctalia.fuzzyScore(wanted, device.name)

    if score then
      table.insert(list, {
        id = `device {device.id}`,
        title = device.name,
        subtitle = text.path(device),
        glyph = text.glyph(device),
        score = score,
      })
    end
  end

  for position, action in actionsOf(current) do
    local score = if wanted == "" then FIRST_SCORE - position / 100 else noctalia.fuzzyScore(wanted, action.title)

    if score then
      table.insert(list, {
        id = `{action.op} {action.value or ""}`,
        title = action.title,
        subtitle = action.subtitle,
        glyph = action.glyph,
        score = score,
      })
    end
  end

  return list
end

function onQuery(typed: string)
  launcher.setResults(typed, results(typed))
end

function onActivate(id: string)
  local op, value = string.match(id, "^(%S+) (.*)$")

  if op == "device" then
    client.openPanel(value)
  elseif op == nil then
    client.openPanel()
  else
    client.send(op :: any, value)
  end
end
