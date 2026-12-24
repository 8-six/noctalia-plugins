--!strict
-- The Flatpak half of the service: which apps have an update, and updating one or all of them.
-- Flatpak asks for no password for this.

local flatpak = require("../lib/flatpak.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")

export type State = { apps: flatpak.Apps?, checkedAt: number?, published: string, icons: { [string]: string? } }

local JOB = "flatpak"
local ICON_SIZE = 48 -- twice what the panel draws
local HOUR_MS = 3600000
local CHECK_TIMEOUT_MS = 60000
local FLATPAK = table.freeze({ "env", "LC_ALL=C", "flatpak" })

local M = {}

-- `apps` stays nil on a computer without Flatpak, and then nothing about it is shown.
function M.new(): State
  local hasFlatpak = noctalia.commandExists("flatpak")

  return {
    apps = if hasFlatpak
      then {
        list = {},
        isChecking = false,
        hasChecked = false,
        hasCheckFailed = false,
        updating = nil,
        hasUpdateFailed = false,
      }
      else nil,
    checkedAt = nil,
    published = "",
    icons = {},
  }
end

function M.publish(state: State)
  local encoded = noctalia.json.encode(state.apps) or ""

  if encoded ~= state.published then
    state.published = encoded
    noctalia.state.set(keys.APPS, state.apps)
  end
end

local function command(...: string): { string }
  local argv: { string } = table.clone(FLATPAK) :: any

  for _, argument in { ... } do
    table.insert(argv, argument)
  end

  return argv
end

function M.check(state: State)
  local apps = state.apps

  if apps == nil or apps.isChecking or apps.updating then
    return
  end

  local listing = command("remote-ls", "--updates", "--app", "--json", "--columns=application,name,ref,download-size")
  state.checkedAt = noctalia.nowMs()
  apps.hasUpdateFailed = false
  apps.isChecking = noctalia.runAsync(listing, function(result)
    apps.isChecking = false
    apps.hasCheckFailed = result.exitCode ~= 0 or result.timedOut

    if apps.hasCheckFailed then
      noctalia.log(`vanilla-os: cannot list the updates of apps: {noctalia.string.trim(result.stderr)}`)
    else
      -- Without any remote the answer is empty instead of an empty list.
      apps.hasChecked = true
      apps.list = flatpak.updates(noctalia.json.decode(result.stdout))
    end

    M.publish(state)
  end, CHECK_TIMEOUT_MS)
  M.publish(state)
end

-- `target` is the ref of an app in the list, or ALL, which brings the runtimes up to date too.
function M.update(state: State, target: string)
  local apps = state.apps

  if apps == nil or apps.updating or (target ~= flatpak.ALL and not flatpak.has(apps.list, target)) then
    return
  end

  local argv = command("update", "--noninteractive", "--assumeyes")

  if target ~= flatpak.ALL then
    table.insert(argv, target)
  end

  if jobs.start(JOB, argv) then
    apps.updating, apps.hasUpdateFailed = target, false
  end

  M.publish(state)
end

-- The first look reads the whole icon theme, which can take longer than a callback may. So it has a tick
-- to itself, and is marked before in case it is cut short.
local function findIcons(state: State, apps: flatpak.Apps)
  for _, app in apps.list do
    if state.icons[app.id] == nil then
      local isFirst = next(state.icons) == nil
      state.icons[app.id] = ""
      state.icons[app.id] = noctalia.appIconPath(app.id, ICON_SIZE) or ""

      if isFirst then
        break
      end
    end
  end

  for _, app in apps.list do
    app.icon = state.icons[app.id]
  end

  M.publish(state)
end

function M.tick(state: State)
  local apps = state.apps

  if apps and #apps.list > 0 then
    findIcons(state, apps)
  end

  local result = if apps then jobs.take(JOB) else nil

  if apps == nil or result == nil then
    return
  end

  if result.exitCode == 0 and apps.updating then
    apps.list = flatpak.without(apps.list, apps.updating)
  end

  local hasFailed = result.exitCode ~= 0
  apps.updating = nil

  if hasFailed then
    noctalia.log(`vanilla-os: flatpak update ended with {result.exitCode}: {noctalia.string.trim(result.output)}`)

    if noctalia.state.get(keys.PANEL_OPEN) ~= true and noctalia.getConfig("notifications") ~= false then
      noctalia.notifyError(noctalia.tr("apps.failed"), noctalia.tr("apps.failed_detail"))
    end
  end

  M.check(state)
  apps.hasUpdateFailed = hasFailed -- until the next check that is not about this update
  M.publish(state)
end

function M.checkWhenDue(state: State)
  local hours = tonumber(noctalia.getConfig("check_hours")) or 0

  if hours > 0 and noctalia.nowMs() - (state.checkedAt or 0) >= hours * HOUR_MS then
    M.check(state)
  end
end

return table.freeze(M)
