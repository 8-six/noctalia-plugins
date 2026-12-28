--!strict
-- How each phase looks and reads in the bar, the panel and the launcher.

local actions = require("../lib/actions.luau")
local container = require("../lib/container.luau")
local flatpak = require("../lib/flatpak.luau")
local snapshot = require("../lib/snapshot.luau")

export type Look = { glyph: string, color: string } -- the color goes through `style.color`

local MINUTE_MS, HOUR_MS, DAY_MS = 60000, 3600000, 86400000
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
