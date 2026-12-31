--!strict
-- The words for what the service publishes.

local network = require("../lib/network.luau")

local MINUTE, HOUR, DAY = 60, 3600, 86400
local KILO = 1000
local UNITS = { "B", "kB", "MB", "GB" }

local GLYPHS: { [string]: string? } = {
  linux = "device-desktop",
  windows = "device-laptop",
  macOS = "device-laptop",
  iOS = "device-mobile",
  android = "device-mobile",
  tvOS = "device-tv",
}

local M = {}

function M.glyph(device: network.Device): string
  if device.canExit or #device.routes > 0 then
    return "server"
  end

  return GLYPHS[device.os] or "device-desktop"
end

function M.state(current: network.Network): string
  if current.busy == "up" then
    return noctalia.tr("state.starting")
  end

  return noctalia.tr(`state.{current.state}`)
end

function M.exitName(device: network.Device): string
  return device.place or device.name
end

function M.exit(current: network.Network): string
  local device = network.exit(current)

  return if device then M.exitName(device) else noctalia.tr("exit.none")
end

function M.online(devices: { network.Device }): string
  return noctalia.tr("devices.online", { online = network.onlineCount(devices), count = #devices })
end

local function age(seconds: number): string
  if seconds < HOUR then
    return noctalia.tr("time.minutes", { count = math.max(1, seconds // MINUTE) })
  elseif seconds < DAY then
    return noctalia.tr("time.hours", { count = seconds // HOUR })
  end

  return noctalia.trp("time.days", seconds // DAY)
end

-- How it is reached now, or since when it is not.
function M.path(device: network.Device): string
  if not device.isOnline then
    local seen = device.lastSeen

    return if seen
      then noctalia.tr("path.seen", { time = age(noctalia.nowMs() // 1000 - seen) })
      else noctalia.tr("path.offline")
  elseif device.path == "relay" then
    return noctalia.tr("path.relay", { region = device.relay })
  end

  return noctalia.tr(`path.{device.path}`)
end

-- The same for its details, where there is room to say what "online" does not.
function M.connection(device: network.Device): string
  return if device.isOnline and device.path == "idle" then noctalia.tr("path.waiting") else M.path(device)
end

function M.ping(ping: network.Ping): string
  local milliseconds = ping.milliseconds

  if ping.isRunning then
    return noctalia.tr("ping.running")
  elseif milliseconds == nil then
    return noctalia.tr("ping.failed")
  end

  local time = math.max(1, math.round(milliseconds))

  return if ping.relay
    then noctalia.tr("ping.relay", { time = time, region = ping.relay })
    else noctalia.tr("ping.direct", { time = time })
end

function M.size(bytes: number): string
  local unit = 1

  while bytes >= KILO and unit < #UNITS do
    bytes /= KILO
    unit += 1
  end

  return if unit > 1 and bytes < 10
    then `{string.format("%.1f", bytes)} {UNITS[unit]}`
    else `{math.round(bytes)} {UNITS[unit]}`
end

function M.speed(bytes: number): string
  return `{M.size(bytes)}/s`
end

return table.freeze(M)
