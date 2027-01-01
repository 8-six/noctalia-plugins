--!strict
-- [[service]] The only entry that runs a container. It opens and closes the room, asks it who is connected, and
-- publishes what the others show.

local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local commands = require("./service/commands.luau")
local doctor = require("./service/doctor.luau")
local engine = require("./service/engine.luau")
local entrance = require("./service/entrance.luau")
local flow = require("./shared/flow.luau")
local images = require("./lib/images.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local opening = require("./service/opening.luau")
local options = require("./lib/options.luau")
local permissions = require("./service/permissions.luau")
local plan = require("./lib/plan.luau")
local registry = require("./service/registry.luau")
local room = require("./lib/room.luau")
local tailscale = require("./service/tailscale.luau")

local OPEN_MS, CLOSED_MS = 2000, 10000 -- between two questions to the room, by whether the panel shows the answer
local UPDATE_MS = 30 * 60 * 1000 -- between two questions to the registry, which only an open panel asks
local PUBLISH_MS = 30 -- several lines at once are shown together

local current = room.empty("starting")
local isPanelOpen = false
local isAsking = false
local failures = 0 -- of the room to answer, in a row
local countedAt = 0 -- when the numbers of `current` were read
local nextUpdateAt = 0
local emptySince = 0 -- since when nobody is in the room, in milliseconds
local isDue = false
local timer: clock.Timer? = nil

local function publish()
  noctalia.state.set(keys.ROOM, current)
end

local function publishSoon()
  if not isDue then
    isDue = true
    clock.after(PUBLISH_MS, function()
      isDue = false
      publish()
    end)
  end
end

local function notifiesOf(what: "people" | "work"): boolean
  local wanted = noctalia.getConfig("notifications") or "all"

  return not isPanelOpen and (wanted == "all" or wanted == what)
end

-- On this computer the page needs no tailnet.
local function enter()
  local record = opening.record()

  if record then
    flow.run(function()
      entrance.enter(record)
    end)
  end
end

local function greet(found: room.Room)
  -- Without numbers from before, everybody would look new.
  if current.people == nil or not notifiesOf("people") then
    return
  end

  local names = room.arrived(found, current)

  if #names > 0 then
    noctalia.notify(noctalia.tr("title"), noctalia.trp("arrived", #names, { names = table.concat(names, ", ") }))
  end
end

-- What the service knows and the room does not say.
local function replace(found: room.Room)
  found.work, found.workImage, found.workedAt = current.work, current.workImage, current.workedAt
  found.step, found.lines, found.problem = current.step, current.lines, current.problem
  found.checks, found.isChecking = current.checks, current.isChecking
  found.saved, found.images = current.saved, current.images
  found.update = if found.state == "on" and found.image == current.image then current.update else nil
  current = found
  publish()
end

local function hasEngine(): boolean
  return noctalia.commandExists("podman") or noctalia.commandExists("docker")
end

local ask: () -> ()
local closeIfEmpty: () -> ()

local function askLater()
  if timer then
    clock.cancel(timer)
  end

  timer = clock.after(if isPanelOpen then OPEN_MS else CLOSED_MS, ask)
end

local function off(isLost: boolean)
  local image: any = noctalia.getConfig("browser")
  local found = room.empty(if hasEngine() then "off" else "missing", image)
  found.isLost = isLost
  replace(found)
end

local function onAnswer(found: room.Room, response: HttpResponse)
  isAsking = false

  -- A busy room may miss one question.
  if not response.ok then
    failures += 1

    if failures > 1 or current.state ~= "on" then
      off(true)

      if timer and not isPanelOpen then
        clock.cancel(timer) -- nothing brings it back by itself
      end
    end

    return
  end

  failures = 0

  local now = noctalia.nowMs()

  -- An answer without numbers is of a room whose owner turned them off.
  if response.status == 200 and room.count(found, response.body) then
    room.measure(found, current, (now - countedAt) / 1000)
    greet(found)
  end

  countedAt = now

  -- With the panel open, somebody is here.
  if isPanelOpen or #(found.people or {}) > 0 then
    emptySince = now
  end

  found.closesAt = room.closesAt(found, emptySince, tonumber(noctalia.getConfig("close_after")) or 0)
  replace(found)
  closeIfEmpty()
end

-- With no room there is nothing to ask again.
function ask()
  local record = opening.record()

  if record == nil then
    off(false)
  elseif not isAsking and current.work == nil then
    local found = room.of(record) :: room.Room
    isAsking = noctalia.http({ url = `http://127.0.0.1:{record.httpPort}/metrics` }, function(response)
      onAnswer(found, response)
    end)
    askLater()
  else
    askLater()
  end
end

local function askUpdate()
  local record = current.record

  if noctalia.getConfig("check_updates") == false then
    current.update = nil
  elseif record and noctalia.nowMs() >= nextUpdateAt then
    nextUpdateAt = noctalia.nowMs() + UPDATE_MS
    flow.run(function()
      local isDone, newer = pcall(registry.update, record)

      if isDone and current.record and current.record.imageId == record.imageId then
        current.update = newer
        publish()
      end
    end)
  end
end

local task: commands.Task = {
  step = function(step)
    current.step = step
    publishSoon()
  end,
  line = function(line)
    room.append(current, line)
    publishSoon()
  end,
}

local function notifyEnd(work: room.Work)
  if (work == "up" or work == "update") and notifiesOf("work") then
    local hasFailed = current.problem ~= nil
    local notify = if hasFailed then noctalia.notifyError else noctalia.notify
    notify(noctalia.tr("title"), noctalia.tr(if hasFailed then "finished.failed" else "finished.done"))
  end
end

-- What the work left, before anything else is asked: the room may take long to answer, or give no answer at all.
local function settle()
  local record = opening.record()

  if record then
    local found = room.of(record) :: room.Room
    found.people, found.startedAt = current.people, current.startedAt
    replace(found)
  else
    off(false)
  end
end

-- One at a time: they all change the same container.
local function run(work: room.Work, image: images.Image?, body: () -> ())
  if current.work then
    return
  end

  current.work, current.workImage = work, if image then image.id else nil
  current.workedAt, current.step = noctalia.nowMs(), nil
  current.lines, current.problem = {}, nil
  publish()

  flow.run(function()
    local isDone, raised = pcall(body)
    local wasCancelled = false

    if not isDone then
      current.problem = commands.problemOf(raised)
      wasCancelled = current.problem == nil
      log.warn(`{work}: {if current.problem then current.problem.cause else "cancelled"}`)
    end

    current.work, current.workImage, current.step = nil, nil, nil
    failures, nextUpdateAt = 0, 0
    settle()

    if not wasCancelled then
      notifyEnd(work)
    end

    ask()
  end)
end

local function open(image: images.Image, wantsNewest: boolean)
  local entersNext = current.state ~= "on" and noctalia.getConfig("open_after_start") == true

  run(if wantsNewest then "update" else "up", image, function()
    opening.open(task, image, wantsNewest)
    emptySince = noctalia.nowMs()

    if entersNext then
      enter()
    end
  end)
end

local function close()
  opening.close(task)
end

function closeIfEmpty()
  local closesAt = current.closesAt

  if closesAt and noctalia.nowMs() >= closesAt and current.work == nil then
    run("down", nil, function()
      close()

      if notifiesOf("work") then
        noctalia.notify(noctalia.tr("title"), noctalia.tr("finished.empty"))
      end
    end)
  end
end

-- Among what this computer has, so that no other image goes.
local function hasImage(id: string?): boolean
  for _, image in current.images do
    if image.id == id then
      return true
    end
  end

  return false
end

local function check()
  if current.isChecking then
    return
  end

  current.isChecking = true
  publish()

  flow.run(function()
    local isDone, checks, saved, found = pcall(doctor.check, current.state == "on")
    current.isChecking = false

    if isDone then
      current.checks, current.saved, current.images = checks, saved, found
    else
      log.error(tostring(checks))
    end

    publish()
  end)
end

local FIXES: { [string]: ((own: options.Options) -> ())? } = {
  docker_off = function(own)
    engine.ready(task, own.engine)
  end,
  docker_access = function(own)
    engine.ready(task, own.engine)
  end,
  operator = function()
    permissions.allowServe(task, tailscale.preferences())
  end,
  firewall = function(own)
    local record = opening.record()
    permissions.allowVideo(task, if record then record.webrtcPort else own.webrtcPort)
    opening.unblock()
  end,
}

local COMMANDS: { [string]: ((value: string?) -> ())? } = {
  refresh = function()
    nextUpdateAt = 0
    ask()
    askUpdate()
  end,
  up = function(value)
    local image = images.find(value) or images.find(current.image)

    if image then
      open(image, false)
    end
  end,
  update = function()
    local image = images.find(current.image)

    if image then
      open(image, true)
    end
  end,
  down = function()
    run("down", nil, close)
  end,
  cancel = commands.cancel,
  open = enter,
  check = check,
  fix = function(value)
    local fix = FIXES[value or ""]

    if fix then
      run("fix", nil, function()
        fix(options.read(noctalia.getConfig))
        check()
      end)
    end
  end,
  forget = function(value)
    local image = images.find(value)

    -- The volume of an open room is in use.
    if image and not (current.state == "on" and current.image == image.id) then
      run("forget", image, function()
        engine.removeVolume(engine.ready(task, options.read(noctalia.getConfig).engine), plan.volume(image))
        check()
      end)
    end
  end,
  remove = function(value)
    if value and hasImage(value) then
      run("remove", nil, function()
        engine.removeImage(engine.ready(task, options.read(noctalia.getConfig).engine), value)
        check()
      end)
    end
  end,
  logs = function()
    local record = current.record or opening.record()
    local name = if record then record.engine elseif noctalia.commandExists("podman") then "podman" else "docker"
    noctalia.runInTerminal(`{name} logs --follow {plan.CONTAINER}`)
  end,
  dismiss = function()
    current.problem = nil
    publish()
  end,
}

local function onPanel(isOpen: boolean?)
  isPanelOpen = isOpen == true
  emptySince = noctalia.nowMs()

  if isPanelOpen then
    current.checks = nil
    ask()
    askUpdate()
  end
end

function update()
  clock.tick()
end

function onResume()
  emptySince = noctalia.nowMs() -- nobody could come in while it slept
  ask()
end

function onConfigChanged()
  ask()
end

-- `noctalia msg plugin 8-six/neko:service all up`, `down` or `refresh`.
function onIpc(event: string, payload: string?)
  if event == "up" or event == "down" or event == "refresh" then
    client.send(event, payload)
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.state.watch(keys.COMMAND, function(command: client.Command)
  local handle = COMMANDS[command.op]

  if handle then
    handle(command.value)
  end
end)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
emptySince = noctalia.nowMs()
entrance.clean()
publish()
ask()
