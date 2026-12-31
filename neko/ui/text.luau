--!strict
-- The words for what the service publishes.

local images = require("../lib/images.luau")
local room = require("../lib/room.luau")

local MINUTE, HOUR, DAY = 60, 3600, 86400
local KILO = 1000
local UNITS = { "B/s", "kB/s", "MB/s", "GB/s" }

local M = {}

function M.image(id: string): string
  local image = images.find(id)

  return if image then image.name else id
end

local function duration(seconds: number): string
  if seconds < HOUR then
    return noctalia.tr("time.minutes", { count = math.max(1, seconds // MINUTE) })
  elseif seconds < DAY then
    return noctalia.tr("time.hours", { count = seconds // HOUR })
  end

  return noctalia.trp("time.days", seconds // DAY)
end

function M.state(current: room.Room): string
  if current.work then
    return noctalia.tr(`work.{current.work}`)
  end

  return noctalia.tr(`state.{current.state}`)
end

-- For how long the room is open, what draws it, and when it closes by itself.
function M.detail(current: room.Room): string
  local startedAt = current.startedAt
  local parts: { string } = {}

  if startedAt then
    local time = duration(noctalia.nowMs() // 1000 - startedAt)
    table.insert(parts, noctalia.tr("stage.since", { time = time }))
  end

  if current.record and current.record.usesNvidia then
    table.insert(parts, "NVIDIA")
  end

  if current.closesAt then
    local left = math.max(0, (current.closesAt :: number) - noctalia.nowMs()) // 1000
    table.insert(parts, noctalia.tr("stage.closes", { time = duration(left) }))
  end

  return if #parts > 0 then table.concat(parts, " · ") else noctalia.tr("state.on")
end

-- Why nobody else can enter.
function M.alone(record: room.Record?): string
  if record == nil or record.alone == nil then
    return noctalia.tr("invite.alone_detail")
  end

  return noctalia.string.trim(`{noctalia.tr(`reason.{record.alone}`)} {record.aloneLine or ""}`)
end

-- Without the port, which does not fit on a screen with a scale.
function M.host(url: string): string
  return string.match(url, "^https?://([^:/]+)") or url
end

function M.clock(milliseconds: number): string
  local seconds = math.max(0, milliseconds // 1000)

  return string.format("%d:%02d", seconds // MINUTE, seconds % MINUTE)
end

function M.speed(bytes: number): string
  local unit = 1

  while bytes >= KILO and unit < #UNITS do
    bytes /= KILO
    unit += 1
  end

  return if unit > 1 and bytes < 10
    then `{string.format("%.1f", bytes)} {UNITS[unit]}`
    else `{math.round(bytes)} {UNITS[unit]}`
end

return table.freeze(M)
