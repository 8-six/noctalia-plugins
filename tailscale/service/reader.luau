--!strict
-- Asks Tailscale for its state. `tailscale debug watch-ipn` stays and tells that something changed, so with the panel
-- closed the state is read only then. Counters of traffic change without a word, so an open panel asks by itself.

local clock = require("../shared/clock.luau")
local flow = require("../shared/flow.luau")
local log = require("../lib/log.luau")
local network = require("../lib/network.luau")
local program = require("../shared/program.luau")
local programs = require("./programs.luau")
local session = require("./session.luau")
local text = require("../ui/text.luau")

local STATUS_MS = 5000
local SETTLE_MS = 300 -- several changes come together
local TRAFFIC_MS, OPEN_MS = 2000, 5000 -- between two questions while the panel is open
local GAP_MS = 5000 -- the least between two while it is closed
local ALONE_MS = 30000 -- while nothing tells of a change
local LEAST_MS = 1000 -- between two states to work out a speed from
local FIRST_RETRY_MS, LAST_RETRY_MS = 5000, 60000

-- It prints one object for each change, and each ends with this line. What is in it is for `status` to say.
local WATCH, CHANGED = { "tailscale", "debug", "watch-ipn" }, "^}"

local measuredAt: number? = nil -- when the counters of the state were read
local askedAt = 0
local isAsking = false
local isAgain = false -- something changed while it was asking
local isWatched = false
local timer: clock.Timer? = nil

local M = {}

local function warn(found: network.Network)
  local loss = network.loss(found, session.current)
  local exit = network.exit(found)

  if loss == nil or session.isPanelOpen or noctalia.getConfig("notifications") == false then
    return
  elseif loss == "exit" and exit then
    local title = noctalia.tr("problem.exit.title", { name = text.exitName(exit) })
    noctalia.notifyError(title, noctalia.tr("problem.exit.advice"))
  else
    noctalia.notifyError(noctalia.tr("blocked.login.title"), noctalia.tr("blocked.login.ended"))
  end
end

local function replace(found: network.Network)
  network.keep(found, session.current)
  session.current = found
  session.publish()
end

local function measure(found: network.Network)
  local now = noctalia.nowMs()

  if measuredAt and now - measuredAt < LEAST_MS then
    network.carry(found, session.current)
    return
  end

  if measuredAt then
    network.measure(found, session.current, (now - measuredAt) / 1000)
  end

  measuredAt = now
end

local function onStatus(result: CommandResult)
  if result.exitCode ~= 0 or result.stdoutTruncated then
    measuredAt = nil
    local isDown = string.find(result.stderr, "tailscaled", 1, true) ~= nil
    replace(network.empty(if isDown then "stopped_service" else "starting"))
    return
  end

  local raw, err = noctalia.json.decode(result.stdout)

  if type(raw) ~= "table" then
    log.warn(`the status is not JSON: {err}`)
    return
  end

  local found = network.of(raw)
  measure(found)
  warn(found)
  replace(found)
end

local function schedule(ms: number)
  if timer then
    clock.cancel(timer)
  end

  timer = clock.after(ms, M.ask)
end

-- Without a time nobody asks until something changes.
local function pause(): number?
  if session.isPanelOpen then
    return if noctalia.getConfig("show_traffic") == false then OPEN_MS else TRAFFIC_MS
  end

  return if isWatched then nil else ALONE_MS
end

function M.ask()
  if isAsking then
    isAgain = true
    return
  end

  if timer then
    clock.cancel(timer)
  end

  isAsking, isAgain = true, false

  flow.run(function()
    if noctalia.commandExists("tailscale") then
      onStatus(programs.run({ "tailscale", "status", "--json" }, STATUS_MS))
    else
      replace(network.empty("missing"))
    end

    isAsking, askedAt = false, noctalia.nowMs()

    local ms = if isAgain then SETTLE_MS else pause()

    if ms then
      schedule(ms)
    end
  end)
end

-- What seldom changes: the choices, and the accounts, which only the operator may see.
function M.askChoices()
  if not noctalia.commandExists("tailscale") then
    return
  end

  flow.run(function()
    local prefs = programs.run({ "tailscale", "debug", "prefs" }, STATUS_MS)
    local accounts = programs.run({ "tailscale", "switch", "--list", "--json" }, STATUS_MS)
    local current = session.current
    current.prefs = network.prefs(if prefs.exitCode == 0 then (noctalia.json.decode(prefs.stdout)) else nil)
      or current.prefs
    current.accounts = network.accounts(if accounts.exitCode == 0 then (noctalia.json.decode(accounts.stdout)) else nil)
    current.hidesAccounts = accounts.exitCode ~= 0 and network.problem(accounts.stderr).cause == "denied"
    session.publish()
  end)
end

local function onChange()
  local gap = if session.isPanelOpen then LEAST_MS else GAP_MS
  schedule(math.max(SETTLE_MS, askedAt + gap - noctalia.nowMs()))
end

-- Until it ends, which it does with the service of Tailscale.
local function watch()
  local event = flow.event()
  local running = program.start(event, WATCH, CHANGED, onChange)

  if running == nil then
    return
  end

  isWatched = true
  M.ask()

  while running.isOpen do
    flow.wait(event)
  end

  isWatched = false
  M.ask()
end

-- Stays for as long as the service does. Tailscale may be missing, stopped, or started again.
function M.follow()
  flow.run(function()
    local retryMs = FIRST_RETRY_MS

    while true do
      local startedAt = noctalia.nowMs()

      if noctalia.commandExists("tailscale") then
        watch()
      end

      if noctalia.nowMs() - startedAt > LAST_RETRY_MS then
        retryMs = FIRST_RETRY_MS
      end

      flow.sleep(retryMs)
      retryMs = math.min(retryMs * 2, LAST_RETRY_MS)
    end
  end)
end

-- After a pause the counters say nothing of the speed now.
function M.restart()
  measuredAt = nil
  M.ask()
end

return M
