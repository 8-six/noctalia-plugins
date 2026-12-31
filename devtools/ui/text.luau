--!strict
-- The words for what the service publishes.

local browsers = require("../lib/browsers.luau")
local flows = require("../lib/flows.luau")
local sessions = require("../lib/session.luau")

local SECOND, MINUTE, HOUR, DAY = 1000, 60, 3600, 86400
local KILO, MEGA = 1000, 1000000

local M = {}

local function decimal(value: number): string
  return (string.gsub(string.format("%.1f", value), "%.", noctalia.tr("decimal")))
end

function M.size(bytes: number?): string
  if bytes == nil then
    return ""
  elseif bytes < KILO then
    return `{bytes} B`
  elseif bytes < MEGA then
    return `{decimal(bytes / KILO)} kB`
  end

  return `{decimal(bytes / MEGA)} MB`
end

function M.duration(ms: number?): string
  if ms == nil then
    return ""
  end

  return if ms < 10 * SECOND then `{ms} ms` else `{decimal(ms / SECOND)} s`
end

-- Only what went wrong has a color. nil leaves the one of the text.
function M.color(flow: flows.Flow): string?
  return if flows.hasFailed(flow) then "error" else nil
end

function M.status(flow: flows.Flow): string
  return tostring(flow.status or (if flow.problem then "×" else "…"))
end

-- For how long, from a time in milliseconds.
function M.since(startedAt: number): string
  local seconds = math.max(0, noctalia.nowMs() - startedAt) // SECOND

  if seconds < HOUR then
    return noctalia.tr("time.minutes", { count = math.max(1, seconds // MINUTE) })
  elseif seconds < DAY then
    return noctalia.tr("time.hours", { count = seconds // HOUR })
  end

  return noctalia.trp("time.days", seconds // DAY)
end

function M.browser(id: string): string
  local known = browsers.find(id)

  return if known then known.name else noctalia.tr("browsers.other")
end

-- Podman or Docker, as they write themselves.
function M.engine(session: sessions.Session): string
  return (string.gsub(session.engine or "", "^%l", string.upper))
end

-- The browser, the way out and the language of a profile.
function M.profile(profile: sessions.Profile): string
  local parts = { M.browser(profile.browser) }

  if profile.proxy ~= "" then
    table.insert(parts, profile.proxy)
  end

  if profile.language ~= "" then
    table.insert(parts, profile.language)
  end

  if not profile.isCaptured then
    table.insert(parts, noctalia.tr("browsers.uncaptured"))
  end

  return table.concat(parts, ", ")
end

-- What the capture does.
function M.capture(session: sessions.Session): string
  local capture = session.capture

  if capture.state ~= "on" then
    return noctalia.tr(`capture.state.{capture.state}`)
  elseif not capture.isRecording then
    return noctalia.tr("capture.state.paused")
  end

  return noctalia.tr("capture.state.on", { time = M.since(capture.startedAt or noctalia.nowMs()) })
end

return table.freeze(M)
