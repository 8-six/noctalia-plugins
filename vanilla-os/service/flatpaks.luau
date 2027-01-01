--!strict
-- The Flatpak half of the service: which apps have an update, and updating some or all of them.
-- Flatpak asks for no password for this.

local flatpak = require("../lib/flatpak.luau")
local jobs = require("./jobs.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local notices = require("./notices.luau")
local problem = require("../lib/problem.luau")

export type State = {
  apps: flatpak.Apps?,
  checkedAt: number, -- the last one with an answer
  nextCheckAt: number, -- not before, so that a check that fails is not repeated every minute
  published: string,
  icons: { [string]: string? }, -- by app, empty for one without
}

local JOB = "flatpak"
local ICON_SIZE = 48 -- twice what the panel draws
local ICON_SECONDS = 0.005
local HOUR_MS = 3600000
local RETRY_MS = 900000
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
        checkProblem = nil,
        updating = nil,
        problem = nil,
        failed = {},
      }
      else nil,
    checkedAt = 0,
    nextCheckAt = 0,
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

local function setIcons(state: State, apps: flatpak.Apps)
  for _, app in apps.list do
    app.icon = state.icons[app.id]
  end
end

function M.check(state: State)
  local apps = state.apps

  if apps == nil or apps.isChecking or apps.updating then
    return
  end

  local listing = command("remote-ls", "--updates", "--app", "--json", "--columns=application,name,ref,download-size")
  state.nextCheckAt = noctalia.nowMs() + RETRY_MS
  apps.problem, apps.failed = nil, {}
  apps.isChecking = noctalia.runAsync(listing, function(result)
    apps.isChecking = false
    local hasFailed = result.exitCode ~= 0 or result.timedOut
    apps.checkProblem = nil

    if hasFailed then
      apps.checkProblem = if result.timedOut then problem.new("network") else problem.of(result.stderr)
      log.warn(`cannot list the updates of apps: {noctalia.string.trim(result.stderr)}`)
    else
      state.checkedAt, apps.hasChecked = noctalia.nowMs(), true
      -- Without any remote the answer is empty instead of an empty list.
      apps.list = flatpak.updates(noctalia.json.decode(result.stdout))
      setIcons(state, apps)
    end

    M.publish(state)
  end, CHECK_TIMEOUT_MS)
  M.publish(state)
end

-- `refs` are of apps in the list, or ALL. With all of them, the runtimes are brought up to date too.
function M.update(state: State, refs: { string })
  local apps = state.apps
  local known = if apps then flatpak.known(apps.list, refs) else {}
  local isAll = apps ~= nil and #known == #apps.list

  if apps == nil or apps.updating or (#known == 0 and not table.find(refs, flatpak.ALL)) then
    return
  end

  local argv = command("update", "--noninteractive", "--assumeyes")

  if not isAll then
    table.move(known, 1, #known, #argv + 1, argv)
  end

  if jobs.start(JOB, argv) then
    apps.updating, apps.problem, apps.failed = known, nil, {}
  end

  M.publish(state)
end

-- The first look reads the whole icon theme, which can take longer than a callback may. So it has a tick
-- to itself, and is marked before in case it is cut short. The others go on in the next tick when they are slow too.
local function findIcons(state: State, apps: flatpak.Apps)
  local hasNew = false
  local startedAt = os.clock()

  for _, app in apps.list do
    if state.icons[app.id] == nil then
      state.icons[app.id] = ""
      state.icons[app.id] = noctalia.appIconPath(app.id, ICON_SIZE) or ""
      hasNew = true

      if os.clock() - startedAt > ICON_SECONDS then
        break
      end
    end
  end

  if hasNew then
    setIcons(state, apps)
    M.publish(state)
  end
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

  local found = if result.exitCode == 0 then nil else problem.of(result.output)
  apps.updating = nil

  if found then
    log.warn(`flatpak update ended with {result.exitCode}: {found.line}`)
    notices.other("apps", found)
  end

  M.check(state)
  apps.problem, apps.failed = found, flatpak.failed(result.output) -- until the next check that is not about this update
  M.publish(state)
end

function M.checkWhenDue(state: State)
  local hours = tonumber(noctalia.getConfig("check_hours")) or 0

  local now = noctalia.nowMs()

  if hours > 0 and now - state.checkedAt >= hours * HOUR_MS and now >= state.nextCheckAt then
    M.check(state)
  end
end

return table.freeze(M)
