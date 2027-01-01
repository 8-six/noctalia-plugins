--!strict
-- [[service]] Reads the limits and the use of every account, now and then, and more often while the panel is open.

local account = require("./lib/account.luau")
local ask = require("./service/ask.luau")
local clock = require("./shared/clock.luau")
local flow = require("./shared/flow.luau")
local folders = require("./lib/folders.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local scan = require("./service/scan.luau")
local usage = require("./lib/usage.luau")

local OPEN_SECONDS = 60 -- between two readings while the panel is open
local RECENT_SECONDS = 20 -- what was read since then is not read again for a panel that opens
local MINUTES = 5

local state: account.State = { accounts = {}, at = nil, isBusy = false, isMissing = false }
local isPanelOpen, isStale = false, false
local timer: clock.Timer? = nil

local function publish()
  noctalia.state.set(keys.STATE, state)
end

local function has(path: string): boolean
  return noctalia.fileExists(path)
end

-- The default folder and those with a name like its, unless the setting lists them.
local function found(): { folders.Folder }
  local home = noctalia.expandPath("~")
  local lines = noctalia.getConfig("accounts")
  local listed = folders.listed(if type(lines) == "table" then lines else {}, home)

  if #listed > 0 then
    return listed
  end

  local list: { folders.Folder } = {}

  if has(`{home}/.claude`) then
    table.insert(list, { path = `{home}/.claude`, name = nil, isDefault = true })
  end

  for _, parent in { home, `{home}/.config` } do
    local names = noctalia.listDir(parent) or {}
    table.sort(names)

    for _, entry in names do
      local name = string.match(entry, "([^/]+)/*$") or entry

      if folders.isLike(name) and has(`{parent}/{name}/.claude.json`) then
        table.insert(list, { path = `{parent}/{name}`, name = nil, isDefault = false })
      end
    end
  end

  return list
end

local function before(id: string): account.Account?
  for _, one in state.accounts do
    if one.id == id then
      return one
    end
  end

  return nil
end

local function answerOf(result: ask.Result): account.Answer
  if result.kind == "reply" then
    local reply = result.reply

    return if reply.limits then "ok" elseif reply.hasPlan then "failed" else "none"
  end

  return if result.kind == "missing" then "unknown" else result.kind
end

-- Waits for both programs.
local function read(folder: folders.Folder): account.Account
  local known = before(folder.path)
  local used, problem = scan.read(folder)
  local result = ask.limits(folder)
  local answer = answerOf(result)
  local reply = if result.kind == "reply" then result.reply else nil
  local plan = if reply and reply.plan then reply.plan elseif known and answer == "failed" then known.plan else nil
  state.isMissing = result.kind == "missing"

  if used == nil then
    log.warn(`the use could not be read: {problem}`)
  end

  local label = if used or known == nil
    then folders.label(folder, plan, if used then used.organization else nil, if used then used.person else nil)
    else known.name

  return {
    id = folder.path,
    name = label,
    plan = plan,
    answer = answer,
    limits = if reply and reply.limits then reply.limits elseif known and answer == "failed" then known.limits else nil,
    usage = if used then used.usage elseif known then known.usage else usage.empty(),
  }
end

local refresh: () -> ()

local function follow()
  if timer then
    clock.cancel(timer)
  end

  local minutes = tonumber(noctalia.getConfig("minutes")) or MINUTES
  local seconds = if isPanelOpen then math.min(OPEN_SECONDS, minutes * 60) else minutes * 60
  timer = clock.after(seconds * 1000, refresh)
end

function refresh()
  -- The settings may have changed what the one that runs reads.
  if state.isBusy then
    isStale = true
    return
  end

  state.isBusy = true
  publish()

  flow.run(function()
    repeat
      isStale = false
      local accounts: { account.Account } = {}

      for i, folder in found() do
        accounts[i] = read(folder)
      end

      state.accounts = accounts
    until not isStale

    state.at, state.isBusy = noctalia.nowMs() // 1000, false
    publish()
    follow()
  end)
end

local function onPanel(isOpen: boolean?)
  isPanelOpen = isOpen == true

  if isPanelOpen and noctalia.nowMs() // 1000 - (state.at or 0) > RECENT_SECONDS then
    refresh()
  elseif not state.isBusy then
    follow()
  end
end

function update()
  clock.tick()
end

function onResume()
  refresh()
end

function onConfigChanged()
  refresh()
end

-- `noctalia msg plugin 8-six/claude-usage:service all refresh`.
function onIpc(event: string)
  if event == "refresh" then
    refresh()
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.state.watch(keys.REFRESH, function()
  refresh()
end)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
refresh()
