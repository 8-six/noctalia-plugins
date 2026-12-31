--!strict
-- [[service]] The only entry that runs the neko program. It reads the file that `neko up` leaves, asks the room on this
-- computer who is connected, and publishes what the others show.

local client = require("./lib/client.luau")
local conf = require("./lib/conf.luau")
local images = require("./lib/images.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local room = require("./lib/room.luau")

local TICK_MS = 1000
local OPEN_MS, CLOSED_MS = 2000, 10000
local UPDATE_MS = 30 * 60 * 1000 -- between two questions to the registry, which only an open panel asks
local ANSWER_MS = 60000
local EXIT = "neko%-exit (%d+)" -- the last line of a stream, since nothing else tells that it ended

-- Where `go install` puts the program, which the session of the shell may not have in its PATH.
local FALLBACK = "~/go/bin/neko"

local stateFile = `{conf.folder(noctalia.getenv("XDG_STATE_HOME"), noctalia.expandPath("~/.local/state"))}/state.json`
local confFile = `{conf.folder(noctalia.getenv("XDG_CONFIG_HOME"), noctalia.expandPath("~/.config"))}/neko.conf`

local current = room.empty("starting")
local isPanelOpen = false
local isAsking = false
local failures = 0 -- of the room to answer, in a row
local countedAt = 0 -- when the numbers of `current` were read
local nextAt = 0
local nextUpdateAt = 0
local opensNext = false -- the page, once the room that was started answers

local function publish()
  noctalia.state.set(keys.ROOM, current)
end

-- nil when it is not installed.
local function program(): string?
  if noctalia.commandExists("neko") then
    return "neko"
  end

  local path = noctalia.expandPath(FALLBACK)

  return if noctalia.fileExists(path) then path else nil
end

local function notifiesOf(what: "people" | "work"): boolean
  local wanted = noctalia.getConfig("notifications") or "all"

  return not isPanelOpen and (wanted == "all" or wanted == what)
end

-- On this computer the page needs no tailnet.
local function open()
  local url = current.urls[#current.urls]

  if url then
    noctalia.runAsync({ "xdg-open", url })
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
  found.lines, found.problem = current.lines, current.problem
  found.diagnosis, found.isDiagnosing = current.diagnosis, current.isDiagnosing
  found.update = if found.state == "on" and found.image == current.image then current.update else nil
  current = found
  publish()

  if opensNext and current.work == nil and current.state == "on" then
    opensNext = false
    open()
  end
end

local function off(isLost: boolean)
  local found = room.empty("off", conf.read(confFile, noctalia.readFile :: any).image)
  found.isLost = isLost
  replace(found)
end

local function onAnswer(found: room.Room, response: HttpResponse)
  isAsking = false

  if not response.ok then
    failures += 1

    -- A busy room may miss one question.
    if failures > 1 or current.state ~= "on" then
      off(true)
    else
      nextAt = 0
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
  replace(found)
end

local function ask()
  nextAt = noctalia.nowMs() + (if isPanelOpen then OPEN_MS else CLOSED_MS)

  if program() == nil then
    replace(room.empty("missing"))
    return
  end

  local content = noctalia.readFile(stateFile)
  local found = if content then room.of((noctalia.json.decode(content))) else nil

  if found == nil then
    off(false)
  elseif not isAsking then
    isAsking = noctalia.http({ url = `{found.urls[#found.urls]}/metrics` }, function(response)
      onAnswer(found, response)
    end)
  end
end

local function askUpdate()
  local path = program()

  if noctalia.getConfig("check_updates") == false then
    current.update = nil
    return
  end

  if path and current.state == "on" and noctalia.nowMs() >= nextUpdateAt then
    nextUpdateAt = noctalia.nowMs() + UPDATE_MS
    noctalia.runAsync({ path, "status" }, function(result)
      if result.exitCode == 0 then
        current.update = room.update(result.stdout)
        publish()
      end
    end, ANSWER_MS)
  end
end

local function finish(work: room.Work, code: number)
  current.work, current.workImage = nil, nil

  if code ~= 0 then
    opensNext = false
    current.problem = room.problem(current.lines)
    log.warn(`{work} ended with {code}`)
  end

  if notifiesOf("work") and work ~= "down" then
    local words = noctalia.tr(if code == 0 then "finished.done" else "finished.failed")
    local notify = if code == 0 then noctalia.notify else noctalia.notifyError
    notify(noctalia.tr("title"), words)
  end

  nextUpdateAt = 0
  ask()
end

-- The first start downloads some gigabytes, so it needs a stream, and that takes a line for the shell. Every word of it
-- is from this file or from lib/images.luau.
local function run(work: room.Work, image: images.Image?, line: string)
  if current.work or program() == nil then
    return
  end

  current.work, current.workImage = work, if image then image.id else nil
  current.workedAt, current.lines, current.problem = noctalia.nowMs(), {}, nil

  opensNext = work == "up" and current.state ~= "on" and noctalia.getConfig("open_after_start") == true

  local name = if noctalia.commandExists("neko") then "neko" else '"$HOME/go/bin/neko"'
  local command = string.gsub(line, "%f[%w]neko%f[%W]", name)

  local isAccepted = noctalia.runStream(`\{ {command}; } 2>&1; echo "neko-exit $?"`, function(output)
    local code = string.match(output, EXIT)

    if code then
      finish(work, tonumber(code) or 1)
    else
      room.append(current, output)
      publish()
    end
  end)

  if not isAccepted then
    current.work, current.workImage = nil, nil
  end

  publish()
end

local function doctor()
  local path = program()

  if path == nil or current.isDiagnosing then
    return
  end

  current.isDiagnosing = noctalia.runAsync({ path, "doctor" }, function(result)
    current.isDiagnosing = false
    current.diagnosis = room.diagnosis(result.stdout)
    publish()
  end, ANSWER_MS)
  publish()
end

local COMMANDS: { [string]: ((value: string?) -> ())? } = {
  refresh = function()
    nextUpdateAt = 0
    ask()
    askUpdate()
  end,
  up = function(value)
    local image = images.find(value) or images.find(current.image)

    if image then
      run("up", image, `neko up --image {image.id}`)
    end
  end,
  down = function()
    run("down", nil, "neko down")
  end,
  update = function()
    local image = images.find(current.image)

    if image then
      run("update", image, `neko update && neko up --image {image.id}`)
    end
  end,
  open = open,
  logs = function()
    local isInPath = noctalia.commandExists("neko")
    noctalia.runInTerminal(if isInPath then "neko logs --follow" else '"$HOME/go/bin/neko" logs --follow')
  end,
  doctor = doctor,
  dismiss = function()
    current.problem = nil
    publish()
  end,
}

local function onCommand(command: client.Command)
  local handle = COMMANDS[command.op]

  if handle then
    handle(command.value)
  end
end

local function onPanel(isOpen: boolean?)
  isPanelOpen = isOpen == true

  if isPanelOpen then
    current.diagnosis = nil
    ask()
    askUpdate()
  end
end

function update()
  if noctalia.nowMs() >= nextAt then
    ask()
  end
end

function onResume()
  ask()
end

-- `noctalia msg plugin 8-six/neko:service all up`, `down` or `refresh`.
function onIpc(event: string)
  if event == "up" or event == "down" or event == "refresh" then
    client.send(event)
  else
    log.warn(`unknown event {event}`)
  end
end

noctalia.setUpdateInterval(TICK_MS)
noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
publish()
ask()
