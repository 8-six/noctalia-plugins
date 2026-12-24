--!strict
-- How each phase looks and reads in the bar, the panel and the launcher.

local actions = require("../lib/actions.luau")
local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local snapshot = require("../lib/snapshot.luau")

export type Look = { glyph: string, color: string, fill: string, onFill: string }

local MINUTE_MS, HOUR_MS, DAY_MS = 60000, 3600000, 86400000
local SHORT_DIGEST = 12
local NAMED_APPS = 2

local function accent(glyph: string): Look
  return { glyph = glyph, color = "primary", fill = "primary_container", onFill = "on_primary_container" }
end

local function quiet(glyph: string): Look
  return { glyph = glyph, color = "on_surface", fill = "surface_container_highest", onFill = "on_surface_variant" }
end

local LOOKS: { [snapshot.Phase]: Look } = {
  unsupported = quiet("plug-connected-x"),
  unknown = quiet("versions"),
  current = quiet("circle-check"),
  available = accent("package-import"),
  downloading = accent("cloud-download"),
  installing = accent("package"),
  stopping = quiet("x"),
  switching = { glyph = "pin", color = "tertiary", fill = "tertiary_container", onFill = "on_tertiary_container" },
  ready = { glyph = "refresh-dot", color = "tertiary", fill = "tertiary_container", onFill = "on_tertiary_container" },
  failed = { glyph = "alert-triangle", color = "error", fill = "error_container", onFill = "on_error_container" },
  previous = { glyph = "history", color = "tertiary", fill = "tertiary_container", onFill = "on_tertiary_container" },
}

local ACTION_GLYPHS: { [actions.Action]: string } = {
  check = "refresh",
  update = "download",
  update_all = "download",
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

function M.action(action: actions.Action, phase: snapshot.Phase): string
  if action == "update" and phase == "failed" then
    return noctalia.tr("action.retry")
  elseif action == "update_all" and phase ~= "available" then
    return noctalia.tr("apps.update_all_apps")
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

function M.lastCheck(current: snapshot.Snapshot): string
  if current.phase == "unsupported" then
    return ""
  elseif current.isChecking then
    return noctalia.tr("check.running")
  elseif current.hasCheckFailed then
    return noctalia.tr("check.failed")
  elseif current.checkedAt == nil then
    return noctalia.tr("check.never")
  end

  local age = noctalia.nowMs() - current.checkedAt

  return if age < MINUTE_MS then noctalia.tr("check.now") else noctalia.tr("check.ago", { time = M.duration(age) })
end

function M.detail(current: snapshot.Snapshot): string
  return noctalia.tr(if M.isCancelled(current) then "detail.blocked" else `detail.{current.phase}`)
end

function M.digest(version: snapshot.Version): string
  return string.sub(string.match(version.digest, ":(.+)$") or version.digest, 1, SHORT_DIGEST)
end

function M.version(version: snapshot.Version): string
  return if version.installedAt
    then noctalia.tr("versions.installed", { date = noctalia.formatTime("%x", version.installedAt) })
    else M.digest(version)
end

-- Nobody knows whether there is something new, so after an update it says when that was.
function M.packages(packages: container.Container): string
  if packages.isUpdating then
    return noctalia.tr("apps.updating")
  elseif packages.result == "failed" then
    return noctalia.tr("apps.not_updated")
  elseif packages.endedAt == nil then
    return noctalia.tr("container.detail")
  end

  local age = noctalia.nowMs() - packages.endedAt

  return if age < MINUTE_MS
    then noctalia.tr("container.updated_now")
    else noctalia.tr("container.updated_ago", { time = M.duration(age) })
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

  if apps.hasCheckFailed then
    return noctalia.tr("check.failed")
  end

  return noctalia.tr(if apps.hasChecked then "apps.current" else "check.never")
end

return table.freeze(M)
