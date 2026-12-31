--!strict
-- How each phase looks and reads in the bar, the panel and the launcher.

local actions = require("../lib/actions.luau")
local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local problem = require("../lib/problem.luau")
local snapshot = require("../lib/snapshot.luau")

export type Look = { glyph: string, color: string } -- the color goes through `style.color`

local SECOND_MS = 1000
local MINUTE_MS, HOUR_MS, DAY_MS = 60000, 3600000, 86400000
local BYTE_UNITS = { "B", "kB", "MB", "GB" }
local SHORT_DIGEST = 12
local NAMED_APPS = 2

local LOOKS: { [snapshot.Phase]: Look } = {
  unsupported = { glyph = "plug-connected-x", color = "on_surface_variant" },
  unknown = { glyph = "versions", color = "on_surface_variant" },
  current = { glyph = "circle-check", color = "on_surface_variant" },
  available = { glyph = "package-import", color = "primary" },
  downloading = { glyph = "cloud-download", color = "primary" },
  installing = { glyph = "package", color = "primary" },
  stopping = { glyph = "x", color = "on_surface_variant" },
  switching = { glyph = "pin", color = "tertiary" },
  ready = { glyph = "refresh-dot", color = "tertiary" },
  failed = { glyph = "alert-triangle", color = "error" },
  previous = { glyph = "history", color = "tertiary" },
}

local ACTION_GLYPHS: { [actions.Action]: string } = {
  check = "refresh",
  update = "download",
  cancel = "x",
  restart = "power",
  back = "history",
  keep = "pin",
}

local M = {}

function M.look(phase: snapshot.Phase): Look
  return LOOKS[phase]
end

function M.title(phase: snapshot.Phase): string
  return noctalia.tr(`phase.{phase}`)
end

-- Whether what there is to say is that the user cancelled the last update.
function M.isCancelled(current: snapshot.Snapshot): boolean
  return current.isBlocked and (current.phase == "available" or current.phase == "current")
end

function M.actionGlyph(action: actions.Action): string
  return ACTION_GLYPHS[action]
end

-- An amount as ABRoot says it, in the units of the language.
function M.bytes(bytes: number): string
  local amount, unit = bytes, 1

  while amount >= 1000 and unit < #BYTE_UNITS do
    amount /= 1000
    unit += 1
  end

  local digits = if amount < 10 and unit > 1 then string.format("%.1f", amount) else string.format("%.0f", amount)

  return `{string.gsub(digits, "%.", noctalia.tr("number.decimal"))} {BYTE_UNITS[unit]}`
end

function M.count(count: number): string
  local digits = string.reverse(string.format("%d", count))
  local grouped = string.gsub(digits, "(%d%d%d)(%d)", `%1{noctalia.tr("number.thousands")}%2`)

  return string.reverse(grouped)
end

function M.action(action: actions.Action, phase: snapshot.Phase): string
  if action == "update" and phase == "failed" then
    return noctalia.tr("action.retry")
  end

  return noctalia.tr(`action.{action}`)
end

-- A span in its largest whole unit, under a minute as zero minutes.
function M.duration(milliseconds: number): string
  if milliseconds >= DAY_MS then
    return noctalia.trp("time.days", milliseconds // DAY_MS)
  elseif milliseconds >= HOUR_MS then
    return noctalia.trp("time.hours", milliseconds // HOUR_MS)
  end

  return noctalia.trp("time.minutes", math.max(0, milliseconds // MINUTE_MS))
end

function M.elapsed(milliseconds: number): string
  local seconds, minutes = milliseconds // SECOND_MS % 60, milliseconds // MINUTE_MS % 60

  if milliseconds >= HOUR_MS then
    return noctalia.tr("elapsed.hours", { hours = milliseconds // HOUR_MS, minutes = minutes })
  elseif milliseconds >= MINUTE_MS then
    return noctalia.tr("elapsed.minutes", { minutes = minutes, seconds = seconds })
  end

  return noctalia.tr("elapsed.seconds", { seconds = math.max(0, seconds) })
end

-- For how long an update has run, or how long it took.
function M.time(current: snapshot.Snapshot): string?
  if current.tookMs then
    return noctalia.tr("elapsed.took", { time = M.elapsed(current.tookMs) })
  end

  return if current.startedAt then M.elapsed(noctalia.nowMs() - current.startedAt) else nil
end

-- The cause in two or three words.
function M.cause(found: problem.Problem): string
  return noctalia.tr(`problem.{found.cause}.title`)
end

-- What to do about it. `root` is the partition that was written.
function M.advice(found: problem.Problem, root: string?): string
  return noctalia.tr(`problem.{found.cause}.detail`, { root = root or "" })
end

function M.problem(found: problem.Problem): string
  return `{M.cause(found)}. {M.advice(found)}`
end

function M.notChecked(found: problem.Problem): string
  return if found.cause == "unknown"
    then noctalia.tr("check.failed")
    else noctalia.tr("check.failed_because", { cause = string.lower(M.cause(found)) })
end

function M.lastCheck(current: snapshot.Snapshot): string
  if current.phase == "unsupported" then
    return ""
  elseif current.isChecking then
    return noctalia.tr("check.running")
  elseif current.checkProblem then
    return M.notChecked(current.checkProblem)
  elseif current.checkedAt == nil then
    return noctalia.tr("check.never")
  end

  local age = noctalia.nowMs() - current.checkedAt

  return if age < MINUTE_MS then noctalia.tr("check.now") else noctalia.tr("check.ago", { time = M.duration(age) })
end

-- nil when the title says it all.
function M.detail(current: snapshot.Snapshot): string?
  if M.isCancelled(current) then
    return noctalia.tr("detail.blocked")
  end

  return if current.phase == "switching" then nil else noctalia.tr(`detail.{current.phase}`)
end

function M.digest(version: snapshot.Version): string
  return string.sub(string.match(version.digest, ":(.+)$") or version.digest, 1, SHORT_DIGEST)
end

function M.version(version: snapshot.Version): string
  return if version.installedAt
    then noctalia.tr("versions.current", { root = version.root, date = noctalia.formatTime("%x", version.installedAt) })
    else noctalia.tr("versions.undated", { root = version.root })
end

function M.containerDetail(current: container.Container): string
  return if current.subsystem
    then noctalia.tr("subsystem.detail", { stack = current.subsystem.stack })
    else noctalia.tr("container.detail")
end

-- What became of the last update. Nobody knows whether there is something new.
function M.container(current: container.Container): string
  if current.isUpdating then
    return noctalia.tr("apps.updating")
  elseif current.result == "failed" then
    return if current.problem then M.cause(current.problem) else noctalia.tr("apps.not_updated")
  elseif current.endedAt == nil then
    return ""
  end

  local age = noctalia.nowMs() - current.endedAt
  local what = if current.subsystem then "subsystem" else "container" -- one is singular, the other is not

  return if age < MINUTE_MS
    then noctalia.tr(`{what}.updated_now`)
    else noctalia.tr(`{what}.updated_ago`, { time = M.duration(age) })
end

-- The first apps by name.
local function names(list: { flatpak.Application }): string
  local first: { string } = {}

  for i = 1, math.min(NAMED_APPS, #list) do
    first[i] = list[i].name
  end

  return table.concat(first, ", ") .. (if #list > NAMED_APPS then "…" else "")
end

function M.apps(apps: flatpak.Apps): string
  if apps.updating then
    return noctalia.tr("apps.updating")
  elseif flatpak.hasFailed(apps) then
    return noctalia.tr("apps.not_updated")
  elseif #apps.list > 0 then
    return names(apps.list)
  elseif apps.isChecking then
    return noctalia.tr("check.running")
  end

  if apps.checkProblem then
    return M.notChecked(apps.checkProblem)
  end

  return noctalia.tr(if apps.hasChecked then "apps.current" else "check.never")
end

return table.freeze(M)
