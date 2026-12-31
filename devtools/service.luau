--!strict
-- [[service]] The only entry that runs programs. It captures, opens browsers, sends requests and looks for the tools
-- each of these needs, and publishes what the others show.

local browsers = require("./lib/browsers.luau")
local capture = require("./service/capture.luau")
local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local commands = require("./service/commands.luau")
local computer = require("./service/computer.luau")
local containers = require("./lib/containers.luau")
local docks = require("./service/docks.luau")
local files = require("./lib/files.luau")
local flow = require("./shared/flow.luau")
local flows = require("./lib/flows.luau")
local hosts = require("./lib/hosts.luau")
local keys = require("./lib/keys.luau")
local live = require("./lib/live.luau")
local log = require("./lib/log.luau")
local lookout = require("./service/lookout.luau")
local plan = require("./lib/plan.luau")
local prober = require("./service/prober.luau")
local profiles = require("./lib/profiles.luau")
local proxies = require("./lib/proxies.luau")
local rules = require("./lib/rules.luau")
local sender = require("./service/sender.luau")
local sessions = require("./lib/session.luau")
local spawner = require("./service/spawner.luau")
local storage = require("./shared/storage.luau")
local talker = require("./service/talker.luau")
local terminal = require("./lib/terminal.luau")
local toolbox = require("./service/toolbox.luau")

local PUBLISH_MS, FLOWS_MS = 30, 300 -- what comes at once is shown together
local WATCH_MS = 2000 -- between two looks at the browsers that are open
local OPENED_MS = 15000 -- the most that a browser takes to show up
local FIND_MS = 60000 -- the most that a search in all answers takes
local ENDING_MS = 400 -- until a program that was told to end is gone
local ADDRESS_MS = 10 * 60 * 1000 -- between two questions for the address
local NOTIFICATION = "onNotification"

local session = sessions.empty()
local list: { flows.Flow } = {}
local known: { profiles.Profile } = {}
local saved: { proxies.Proxy } = {}
local isDue, areFlowsDue = false, false
local isWatching = false
local isStarting = false
local nextAddressAt = 0
local shown: { [string]: boolean? } = {} -- the pages that show, by their names

local function publishSoon()
  if isDue then
    return
  end

  isDue = true
  clock.after(PUBLISH_MS, function()
    isDue = false
    session.profiles = {}

    for i, profile in known do
      session.profiles[i] = profiles.public(profile)
    end

    noctalia.state.set(keys.SESSION, session)
  end)
end

local function publishFlowsSoon()
  if areFlowsDue or not (shown.home or shown.traffic) then
    return
  end

  areFlowsDue = true
  clock.after(FLOWS_MS, function()
    areFlowsDue = false
    noctalia.state.set(keys.FLOWS, list)
  end)
end

local function save()
  storage.write(files.PROFILES, known)
  publishSoon()
end

-- Runs a piece of work, and shows what ended it.
local function run(name: string, body: () -> ())
  flow.run(function()
    local isDone, raised = pcall(body)
    local problem = if isDone then nil else commands.problemOf(raised)

    if problem then
      session.problem = problem
      log.warn(`{name}: {problem.cause}`)
    end

    publishSoon()
  end)
end

local function firstPort(): number
  return tonumber(noctalia.getConfig("first_port")) or 18800
end

local function listeners(): { capture.Listener }
  local port = firstPort()
  local own: { capture.Listener } = {
    { profile = profiles.TERMINAL, port = port + profiles.TERMINAL_SLOT },
  }

  for _, profile in known do
    if profile.isCaptured and profile.state == "open" then
      local proxy = browsers.proxy(profile.proxy)
      table.insert(own, {
        profile = profile.id,
        port = port + profile.slot,
        upstream = if proxy then `{proxy.scheme}://{proxy.host}:{proxy.port}` else nil,
        login = if proxy and proxy.user then `{proxy.user}:{proxy.password}` else nil,
      })
    end
  end

  return own
end

local hearer: capture.Hearer = {
  onFlows = function(news)
    flows.merge(list, news)
    session.capture.count = math.max(session.capture.count, tonumber(news[#news].number) or 0)
    publishFlowsSoon()
    publishSoon()
  end,
  onHits = function(hits)
    session.hits = hits
    publishSoon()
  end,
  onEnd = function(line)
    session.capture.state, session.capture.startedAt = "off", nil

    if line ~= "" then
      session.problem = { cause = "capture", line = line }
      log.warn("mitmproxy ended")
    end

    publishSoon()
  end,
}

local function forgetFlows()
  list, session.capture.count, session.detail = {}, 0, nil
  session.found, session.compared = nil, nil
  noctalia.state.set(keys.FLOWS, list)
end

-- Podman and Docker see only the folders of the plugin, so they get a copy of the file of a rule.
local function reachable(rule: rules.Rule, isContained: boolean): string
  if rule.kind ~= "file" or not isContained then
    return rule.value
  end

  local copy = `{files.path(files.PRIVATE)}/rule-{rule.id}-{string.match(rule.value, "[^/]*$")}`
  commands.run({ "cp", "--", noctalia.expandPath(rule.value), copy })

  return copy
end

local function applyRules()
  if not capture.isOn() then
    return
  end

  local state = session.tools.mitmproxy
  local isContained = state ~= nil and state.way == "container"
  local own = {}

  for _, rule in rules.list(storage.read(files.RULES)) do
    if rule.isOn then
      table.insert(own, { id = rule.id, kind = rule.kind, match = rule.match, value = reachable(rule, isContained) })
    end
  end

  capture.ask("rules", own)
end

-- Waits until it captures. Two that ask at once share one start.
local function ensureCapture()
  while isStarting do
    flow.sleep(PUBLISH_MS)
  end

  if capture.isOn() then
    return
  end

  local runner = toolbox.runner(session, "mitmproxy")
  local data, plugin = files.path(""), noctalia.pluginDir()

  if data == nil or plugin == nil then
    commands.fail("capture", "no data folder")
  end

  isStarting, session.capture.state = true, "starting"
  publishSoon()
  forgetFlows()

  local isDone, raised = pcall(function()
    capture.start(runner, {
      data = string.sub(data :: string, 1, -2),
      private = files.path(files.PRIVATE) or "",
      authority = files.path(files.AUTHORITY) or "",
      plugin = plugin :: string,
      port = firstPort(),
      trusted = noctalia.getConfig("trusted_authorities") or "",
    }, hearer)
  end)

  isStarting = false

  if not isDone then
    session.capture.state = "off"
    error(raised, 0)
  end

  session.capture.state, session.capture.isRecording = "on", true
  session.capture.startedAt, session.hits = noctalia.nowMs(), {}
  applyRules()
end

local function openIds(): { string }
  local ids: { string } = {}

  for _, profile in known do
    if profile.state == "open" then
      table.insert(ids, profile.id)
    end
  end

  return ids
end

local function askToKeep(profile: profiles.Profile)
  if shown.home then
    return
  end

  noctalia.notify(noctalia.tr("asking.title", { name = profile.name }), noctalia.tr("asking.detail"), {
    actions = {
      { id = "keep", label = noctalia.tr("asking.keep") },
      { id = "discard", label = noctalia.tr("asking.discard") },
    },
    onAction = NOTIFICATION,
    context = profile.id,
  })
end

-- Sees which browsers are gone. Without an open one there is nothing to look at.
local function watch()
  local ids = openIds()

  if #ids == 0 then
    isWatching = false
    return
  end

  local open = spawner.open(ids)
  -- One that opened while the last look ran is not in it.
  for _, profile in known do
    if profile.state == "open" and not table.find(ids, profile.id) then
      open[profile.id] = true
    end
  end

  if profiles.reconcile(known, open, false, noctalia.nowMs()) then
    save()

    for _, profile in known do
      if profile.state == "asking" and table.find(ids, profile.id) then
        askToKeep(profile)
      end
    end
  end

  clock.after(WATCH_MS, function()
    flow.run(watch)
  end)
end

local function watchSoon()
  if not isWatching then
    isWatching = true
    clock.after(WATCH_MS, function()
      flow.run(watch)
    end)
  end
end

local function waitUntilOpen(profile: profiles.Profile)
  local deadline = noctalia.nowMs() + OPENED_MS

  repeat
    flow.sleep(PUBLISH_MS * 10)

    if spawner.open({ profile.id })[profile.id] then
      return
    end
  until noctalia.nowMs() > deadline

  commands.fail("browser", spawner.lastLine(profile.id))
end

local function trustOf(profile: profiles.Profile): spawner.Trust
  if not profile.isCaptured then
    return { key = nil, proxy = profile.proxy }
  end

  ensureCapture()
  capture.ask("listen", listeners())

  return { key = capture.key(), proxy = `http://127.0.0.1:{firstPort() + profile.slot}` }
end

local function open(profile: profiles.Profile)
  if profile.state == "open" then
    return
  end

  local before = profile.state
  profile.state = "open"
  publishSoon()

  local isDone, raised = pcall(function()
    spawner.start(profile, trustOf(profile), function(folder)
      return if profile.browser == browsers.CUSTOM then { profile.binary } else toolbox.browser(profile.browser, folder)
    end, function()
      return toolbox.runner(session, "certutil")
    end)
    waitUntilOpen(profile)
  end)

  if not isDone then
    profile.state = before
    save()
    error(raised, 0)
  end

  profile.usedAt = noctalia.nowMs()
  save()
  watchSoon()
end

local function discard(id: string)
  local position = nil

  for i, profile in known do
    if profile.id == id and profile.state ~= "open" then
      position = i
    end
  end

  if position == nil then
    return
  end

  table.remove(known, position)
  save()
  spawner.discard(id)

  if capture.isOn() then
    capture.ask("forget", id)
  end
end

local function keep(id: string)
  local profile = profiles.find(known, id)

  if profile and profile.state ~= "open" then
    profile.isKept, profile.state = true, "closed"
    save()
  end
end

-- The form of the panel. It says itself whether to open the browser next.
local function saveForm()
  local form = storage.read(files.FORM)
  local given = if type(form) == "table" then profiles.restored(form.profile) else nil

  if given == nil or profiles.mistake(given) then
    return
  end

  -- The id of a new one is only of the form.
  local profile = if form.isNew == true then nil else profiles.find(known, given.id)

  if profile == nil then
    profile = profiles.new(known, given.browser, given.isCaptured)
    table.insert(known, profile)
  end

  local own = profile :: profiles.Profile
  own.name, own.browser, own.binary, own.flags = given.name, given.browser, given.binary, given.flags
  own.proxy, own.language, own.isCaptured = given.proxy, given.language, given.isCaptured
  own.isKept = true -- somebody who fills in a form wants to find it again
  save()

  if form.opens == true then
    open(own)
  end
end

-- What to send and with which program. nil while another one is on its way.
local function outgoing(): (sender.Order?, plan.Runner?)
  local order = sender.order()

  if order == nil or session.sending.state ~= "idle" then
    return nil, nil
  end

  local request = order.request
  local isPlain = request.target ~= "" and not sessions.has(session, "curl-impersonate")

  if isPlain then
    request.target = ""
  end

  local runner = toolbox.runner(session, if request.target == "" then "curl" else "curl-impersonate")
  session.sending.problem, session.sending.isPlain, session.sending.trim = nil, isPlain, nil

  return order, runner
end

local function failSending(raised: any)
  local problem = commands.problemOf(raised)
  session.sending.problem = if problem then problem.line else nil
end

local function send()
  local order, runner = outgoing()

  if order == nil or runner == nil then
    return
  end

  local isMeasure = order.times > 1
  session.sending.state = if isMeasure then "measuring" else "sending"
  publishSoon()

  local isDone, result = pcall((if isMeasure then sender.measure else sender.send) :: any, order, runner)
  session.sending.state = "idle"

  if not isDone then
    failSending(result)
    session.sending.answer = if isMeasure then session.sending.answer else nil
  elseif isMeasure then
    session.sending.measure = result
  else
    session.sending.answer, session.sending.measure = result, nil
  end
end

local function trim()
  local order, runner = outgoing()

  if order == nil or runner == nil then
    return
  end

  session.sending.state = "trimming"

  local isDone, result = pcall(sender.trim, order, runner, function(sent)
    session.sending.tried = sent
    publishSoon()
  end)
  session.sending.state = "idle"

  if isDone then
    session.sending.trim = { removed = result, sent = session.sending.tried or 0, t = noctalia.nowMs() }
  else
    failSending(result)
  end
end

local function look()
  toolbox.look(session)
  publishSoon()
end

local function onTool(value: string?, act: (id: string, way: string) -> ())
  local id, way = string.match(value or "", "^(%S+) ?(.*)$")

  if id and way then
    act(id, way)
    look()
  end
end

local function report(work: sessions.Work)
  session.work = work
  publishSoon()
end

-- One at a time, since the page shows one.
local function change(value: string?, act: (id: string, way: string) -> ())
  if session.work then
    return
  end

  local isDone, raised = pcall(onTool, value, act)
  session.work = nil

  if not isDone then
    error(raised, 0)
  end
end

local function talk()
  local order = storage.read(files.TALKING)

  if type(order) ~= "table" or (order.kind ~= "socket" and order.kind ~= "events") then
    return
  end

  local runner = toolbox.runner(session, "python")
  local request = live.draft({ socket = order.request }).socket
  talker.close()

  local state = live.new(order.kind)
  state.startedAt = noctalia.nowMs()
  session.live = state
  local trusted = noctalia.getConfig("trusted_authorities") or ""
  talker.talk(runner, state, request, sender.cookies(request.session, request.url), trusted, publishSoon)
end

local function lookAtHost(typed: string)
  local name, port = hosts.target(typed)

  if name == nil then
    return
  end

  local runner = toolbox.runner(session, "python")
  local host = hosts.new(name, port)
  session.host = host
  publishSoon()
  lookout.look(runner, noctalia.getConfig("trusted_authorities") or "", host, publishSoon)
end

-- A profile goes on with the address of its proxy when that changes.
local function followProxies()
  local before = saved
  saved = proxies.list(storage.read(files.PROXIES))

  for _, old in before do
    local new = proxies.find(saved, old.id)

    if new == nil or new.address ~= old.address then
      session.proxies[old.id] = nil
    end

    for _, profile in known do
      if new and new.address ~= old.address and profile.proxy == old.address then
        profile.proxy = new.address
      end
    end
  end

  save()
end

-- Whose networks they come out of, which needs Python. Without it the address has to do.
local function nameExits(tried: { proxies.Proxy })
  local exits: { string } = {}

  for _, proxy in tried do
    table.insert(exits, (session.proxies[proxy.id] or {} :: any).exit)
  end

  if #exits == 0 or not sessions.has(session, "python") then
    return
  end

  local owners = lookout.owners(toolbox.runner(session, "python"), exits)

  for _, proxy in tried do
    local result = session.proxies[proxy.id]
    local owner = if result and result.exit then owners[result.exit] else nil

    if result and owner then
      result.country, result.owner = owner.country, owner.name
    end
  end
end

local function tryProxies(id: string?)
  local service = noctalia.getConfig("address_service")
  local one = proxies.find(saved, id)
  local wanted = if one then { one } else table.clone(saved)

  if #wanted == 0 then
    return
  elseif type(service) ~= "string" or service == "" then
    commands.fail("service")
  end

  prober.try(toolbox.runner(session, "curl"), service :: string, wanted, session.proxies, publishSoon)
  session.triedAt = noctalia.nowMs()
  publishSoon()
  nameExits(wanted)
end

local function lookAtContainers()
  local found = docks.look()
  local before = session.containers
  session.containers = found

  -- What they used a moment ago, until there is news.
  for _, own in found.list do
    local old = containers.find(before, own.id)

    if old and own.state == "running" then
      own.cpu, own.memory = old.cpu, old.memory
    end
  end

  publishSoon()
  docks.addUse(found)
end

local function followLog(id: string?)
  local own = containers.find(session.containers, id)

  if own == nil then
    session.log = nil
    docks.leave()
    return
  end

  docks.follow(own, function()
    session.log = { id = own.id, t = noctalia.nowMs() }
    publishSoon()
  end)
end

local function act(value: string?)
  local action, id = string.match(value or "", "^(%l+) (%w+)$")
  local own = containers.find(session.containers, id)

  if own == nil or session.acting or not (action == "start" or action == "stop" or action == "restart") then
    return
  end

  session.acting = id
  publishSoon()
  local isDone, raised = pcall(docks.act, own, action)
  session.acting = nil
  lookAtContainers()

  if not isDone then
    error(raised, 0)
  end
end

local function lookAtComputer()
  -- The page shows how to get it, which says more than a problem.
  if not sessions.has(session, "iproute2") then
    return
  end

  session.computer = computer.look(toolbox.runner(session, "iproute2"))
  publishSoon()
  session.containers = docks.look() -- the names of the ports that they hold
end

local COMMANDS: { [client.Op]: (value: string?) -> () } = {
  look = function()
    look()
    toolbox.versions(session)
  end,
  use = function(value)
    onTool(value, toolbox.choose)
  end,
  point = function(value)
    onTool(value, toolbox.point)
  end,
  get = function(value)
    change(value, function(id, way)
      toolbox.get(id, way, report)
    end)
  end,
  remove = function(value)
    change(value, function(id, way)
      toolbox.remove(id, way, report)
    end)
  end,
  cancel = function()
    toolbox.cancel()
  end,
  start = function()
    ensureCapture()
    capture.ask("listen", listeners())
  end,
  stop = function()
    capture.stop()
  end,
  record = function(value)
    capture.ask("record", value == "on")
    session.capture.isRecording = value == "on"
  end,
  clear = function()
    if capture.isOn() then
      capture.ask("clear")
    end

    forgetFlows()
  end,
  detail = function(value)
    if value and capture.isOn() then
      local isThere = capture.ask("detail", value)
      session.detail = if isThere then { number = value, t = noctalia.nowMs() } else nil
    end
  end,
  find = function()
    local wanted = storage.read(files.WANTED)

    if type(wanted) == "table" and type(wanted.text) == "string" and capture.isOn() then
      session.found = { t = noctalia.nowMs(), isLooking = true }
      publishSoon()
      local isDone, raised = pcall(capture.ask, "find", wanted.text, FIND_MS)
      session.found = if isDone then { t = noctalia.nowMs(), isLooking = false } else nil

      if not isDone then
        error(raised, 0)
      end
    end
  end,
  compare = function(value)
    local one, other = string.match(value or "", "^(%d+) (%d+)$")

    if one and other and capture.isOn() then
      local areThere = capture.ask("compare", { one, other })
      session.compared = { t = noctalia.nowMs(), isGone = not areThere }
    end
  end,
  rules = applyRules,
  har = function()
    local name = noctalia.formatTime("capture-%Y%m%d-%H%M%S.har")
    local path = capture.ask("har", name)
    noctalia.copyToClipboard(tostring(path), "text/plain")
    noctalia.notify(noctalia.tr("har.title"), noctalia.tr("har.detail", { path = tostring(path) }))
  end,
  web = function()
    ensureCapture()
    noctalia.runAsync({ "xdg-open", capture.page(firstPort()) })
  end,
  terminal = function()
    ensureCapture()
    capture.ask("listen", listeners())
    noctalia.runInTerminal(terminal.command(firstPort() + profiles.TERMINAL_SLOT, files.path(files.AUTHORITY) or ""))
  end,
  open = function(value)
    local browser, mode = string.match(value or "", "^(%S+) ?(%S*)$")

    if browser then
      local isCaptured = if mode == "" then noctalia.getConfig("capture_browsers") ~= false else mode == "capture"
      local profile = profiles.new(known, browser, isCaptured)
      table.insert(known, profile)

      local isDone, raised = pcall(open, profile)

      -- A clean one that never opened leaves nothing behind.
      if not isDone then
        discard(profile.id)
        error(raised, 0)
      end
    end
  end,
  resume = function(value)
    local profile = profiles.find(known, value)

    if profile then
      open(profile)
    end
  end,
  close = function(value)
    if profiles.find(known, value) then
      spawner.close(value :: string)
    end
  end,
  keep = function(value)
    keep(value or "")
  end,
  discard = function(value)
    discard(value or "")
  end,
  save = saveForm,
  send = send,
  trim = trim,
  abort = function()
    sender.abort()
  end,
  talk = talk,
  say = talker.say,
  message = function(value)
    if session.live then
      talker.show(session.live, tonumber(value))
    end
  end,
  hush = function()
    if session.live then
      talker.clear(session.live, publishSoon)
    end
  end,
  hang = talker.close,
  host = function(value)
    lookAtHost(value or "")
  end,
  resolve = function()
    if session.host then
      lookout.compare(toolbox.runner(session, "python"), session.host)
    end
  end,
  proxies = followProxies,
  try = tryProxies,
  containers = lookAtContainers,
  log = followLog,
  act = act,
  enter = function(value)
    local own = containers.find(session.containers, value)

    if own then
      docks.terminal(own)
    end
  end,
  computer = lookAtComputer,
  finish = function(value)
    local pid, program = string.match(value or "", "^(%d+) (.+)$")

    if pid and program then
      computer.finish(pid, program)
      flow.sleep(ENDING_MS)
      lookAtComputer()
    end
  end,
  dismiss = function()
    session.problem = nil
  end,
}

local function askAddress()
  local service = noctalia.getConfig("address_service")

  if type(service) ~= "string" or service == "" then
    session.address = nil
    publishSoon()
  elseif noctalia.nowMs() >= nextAddressAt then
    nextAddressAt = noctalia.nowMs() + ADDRESS_MS
    noctalia.http({ url = service }, function(response)
      local address = string.match(response.body or "", "^%s*([%x%.:]+)%s*$")
      session.address = if response.status == 200 then address else nil
      publishSoon()
    end)
  end
end

local function start()
  local private = files.path(files.PRIVATE)

  if private == nil then
    log.error("no data folder")
    return
  end

  noctalia.mkdirAll(private)
  commands.run({ "chmod", "700", private })
  known = profiles.list(storage.read(files.PROFILES))
  saved = proxies.list(storage.read(files.PROXIES))
  profiles.reconcile(known, spawner.open(openIds()), true, noctalia.nowMs())
  save()
  look()

  -- A browser that outlived the shell of the desktop has a proxy that did not.
  for _, profile in known do
    if profile.state == "open" and profile.isCaptured then
      ensureCapture()
      capture.ask("listen", listeners())
      break
    end
  end

  if #openIds() > 0 then
    watchSoon()
  end
end

function update()
  clock.tick()
end

function onConfigChanged()
  nextAddressAt = 0

  if shown.home then
    askAddress()
  end
end

-- An answer to the question whether to keep a profile.
function onNotification(id: string, profile: string)
  if id == "keep" or id == "discard" then
    client.send(id, profile)
  end
end

-- `noctalia msg plugin 8-six/devtools:service all start`, `stop`, `open` with a browser, or `terminal`.
function onIpc(event: string, payload: string?)
  if event == "start" or event == "stop" or event == "open" or event == "terminal" then
    client.send(event, payload)
  else
    log.warn(`unknown event {event}`)
  end
end

function onExit()
  capture.stop()
  talker.stop()
end

noctalia.state.watch(keys.COMMAND, function(command: client.Command)
  local handle = COMMANDS[command.op]

  if handle then
    run(command.op, function()
      handle(command.value)
    end)
  end
end)

local function followPage(page: string)
  noctalia.state.watch(keys.open(page), function(isOpen)
    shown[page] = isOpen == true

    if isOpen then
      askAddress()
      publishFlowsSoon()
    end

    if isOpen and page == "home" then
      run("look", look)
    end
  end)
end

followPage("home")

for _, page in keys.WINDOWS do
  followPage(page)
end

publishSoon()
run("start", start)
