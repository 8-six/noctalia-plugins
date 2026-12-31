--!strict
-- Podman or Docker, and the one container in it that is the room.

local commands = require("./commands.luau")
local engines = require("../lib/engines.luau")
local flow = require("../shared/flow.luau")
local images = require("../lib/images.luau")
local permissions = require("./permissions.luau")
local plan = require("../lib/plan.luau")
local room = require("../lib/room.luau")

export type Problem = engines.Problem | "engine_missing"
export type Found = { name: plan.EngineName?, problem: Problem?, errors: string }
export type Local = { id: string, digests: any } -- an image on this computer

local LONG_MS = 60000 -- the most that the host allows
local READY_MS, STEP_MS = 60000, 250
local STEPS_PER_LOOK = 4
local STOP_SECONDS = 20 -- the process manager of Neko gives each browser 10
local REPAIRS = 2 -- start Docker, and be allowed to use it

local SOURCE = "org.opencontainers.image.source=https://github.com/m1k1o/neko"
local NAMELESS = "<none>"

local OLD_FOLDER = "/old"
local OWNER = "1000:1000"
-- A volume belongs to root when the image has no such folder, and Chromium leaves locks behind when it is killed.
local PREPARE = [[cd "$1" && rm -f SingletonCookie SingletonLock SingletonSocket && chown "$2" . && cat "$3"]]
local IMPORT = [[cp -a "$3/." "$1" && chown -R "$2" "$1"]]

local M = {}

-- The first engine that is ready, or why there is none. Never asks for a permission.
function M.find(setting: string): Found
  local found: Found = { name = nil, problem = "engine_missing", errors = "" }

  for _, name in engines.wanted(setting) do
    if noctalia.commandExists(name) then
      local result = commands.run(engines.probe(name))
      local problem = engines.problem(name, result.exitCode, result.stdout, result.stderr)
      found = { name = name, problem = problem :: Problem?, errors = commands.lastLine(result.stderr) } :: Found

      if problem == nil then
        break
      end
    end
  end

  return found
end

-- As `find`, but does what it takes.
function M.ready(task: commands.Task, setting: string): plan.EngineName
  for _ = 1, REPAIRS do
    local found = M.find(setting)

    if found.problem == "docker_off" then
      permissions.startDocker(task)
    elseif found.problem == "docker_access" then
      permissions.allowDocker(task, engines.socket(found.errors))
    else
      break
    end
  end

  local found = M.find(setting)

  if found.name == nil or found.problem then
    commands.fail(found.problem or "engine_missing", found.errors)
  end

  return found.name :: plan.EngineName
end

-- Empty without a container. The label keeps the plugin away from one that somebody else named neko.
function M.state(name: plan.EngineName): string
  local command = {
    name,
    "ps",
    "--all",
    "--format={{.State}}",
    `--filter=name=^{plan.CONTAINER}$`,
    `--filter=label={plan.LABEL}`,
  }

  return noctalia.string.trim(commands.output(command, "engine_failed"))
end

-- nil when it was not downloaded.
function M.image(name: plan.EngineName, reference: string): Local?
  -- Podman knows `.Id` only outside of `json`.
  local format = "--format={{.Id}} {{json .RepoDigests}}"
  local result = commands.run({ name, "image", "inspect", format, reference })
  local id, digests = string.match(result.stdout, "^(%S+) ([^\n]+)")

  return if result.exitCode == 0 and id and digests then { id = id, digests = noctalia.json.decode(digests) } else nil
end

function M.pull(task: commands.Task, name: plan.EngineName, reference: string)
  task.step("pulling")

  local code, line = commands.follow(task, { name, "pull", reference })

  if code ~= 0 then
    commands.fail("download", line)
  end
end

-- The images of Neko, by the label that its project gives them. Those without a name are what an update left behind,
-- and Docker hides them without `--all`.
function M.images(name: plan.EngineName): { room.Local }
  local found: { room.Local } = {}
  local format = "--format={{.ID}} {{.Repository}}:{{.Tag}} {{.Size}}"
  local result = commands.run({ name, "images", "--all", format, `--filter=label={SOURCE}` })

  for line in string.gmatch(result.stdout, "[^\n]+") do
    local id, reference, size = string.match(line, "^(%S+) (%S+) (.+)$")

    if id == nil or reference == nil or size == nil then
      continue
    end

    local image, usesNvidia = images.ofReference(reference)
    local spaced = string.gsub(size, "(%d)(%a)", "%1 %2") -- only Podman writes "2 GB"

    if image or string.find(reference, NAMELESS, 1, true) then
      table.insert(
        found,
        { id = id, browser = if image then image.id else nil, usesNvidia = usesNvidia, size = spaced }
      )
    end
  end

  return found
end

-- Fails for an image that a container has.
function M.removeImage(name: plan.EngineName, id: string)
  commands.output({ name, "rmi", id }, "engine_failed", LONG_MS)
end

-- A container that ends by itself, with the saved logins of a browser in it.
local function helper(
  name: plan.EngineName,
  own: plan.Plan,
  extra: { string },
  script: string,
  last: string
): { string }
  local profile = plan.profile(own) :: string
  local command = { name, "run", "--rm", "--pull=never", "--network=none", "--user=0:0", "--entrypoint=sh" }

  if name == "podman" then
    table.insert(command, plan.PODMAN_USER)
  end

  table.insert(command, `--volume={plan.volume(own.image)}:{profile}`)
  table.move(extra, 1, #extra, #command + 1, command)

  for _, word in { plan.reference(own), "-c", script, "sh", profile, OWNER, last } do
    table.insert(command, word)
  end

  return command
end

function M.hasVolume(name: plan.EngineName, volume: string): boolean
  return commands.run({ name, "volume", "inspect", volume }).exitCode == 0
end

function M.removeVolume(name: plan.EngineName, volume: string)
  commands.output({ name, "volume", "rm", volume }, "engine_failed", LONG_MS)
end

-- Makes the volume ready, and returns the policies of the image. An empty volume starts as the folder of the image,
-- whose preferences block the camera and the microphone.
function M.prepare(own: plan.Plan): string
  return commands.output(helper(own.engine, own, {}, PREPARE, own.image.policy :: string), "start", LONG_MS)
end

-- Copies the logins that the `neko` command of the toolbox saved in a folder, which stays as it is.
function M.import(task: commands.Task, own: plan.Plan, folder: string)
  local extra = { `--volume={folder}:{OLD_FOLDER}:ro`, "--security-opt=label=disable" }
  local code, line = commands.follow(task, helper(own.engine, own, extra, IMPORT, OLD_FOLDER))

  if code ~= 0 then
    M.removeVolume(own.engine, plan.volume(own.image)) -- half of the logins would look like all of them
    commands.fail("start", line)
  end
end

-- Brave and Vivaldi do not close when the process manager of Neko asks, and would be killed before they save the last
-- logins. They need a signal of their own, after the manager was told not to start them again.
local function closeBrowser(name: plan.EngineName)
  if commands.run({ name, "kill", "--signal=TERM", plan.CONTAINER }).exitCode == 0 then
    commands.run({ name, "exec", plan.CONTAINER, "pkill", "-TERM", "-o", "-x", "brave|vivaldi-bin" })
  end
end

function M.remove(name: plan.EngineName)
  local state = M.state(name)

  if state == "" then
    return
  elseif state == "running" then
    closeBrowser(name)
    commands.output({ name, "stop", "-t", tostring(STOP_SECONDS), plan.CONTAINER }, "engine_failed", LONG_MS)
  end

  commands.output({ name, "rm", plan.CONTAINER }, "engine_failed", LONG_MS)
end

local function answers(port: number): boolean
  local response: HttpResponse = flow.await(function(onDone)
    if not noctalia.http({ url = `http://127.0.0.1:{port}/health` }, onDone) then
      onDone({ ok = false, status = 0, body = "" })
    end
  end)

  return response.ok and response.status == 200
end

-- The last words of a room that did not open.
local function tellWhy(task: commands.Task, name: plan.EngineName)
  local result = commands.run({ name, "logs", "--tail=30", plan.CONTAINER })

  for line in string.gmatch(`{result.stdout}\n{result.stderr}`, "[^\n]+") do
    task.line(line)
  end
end

function M.start(task: commands.Task, own: plan.Plan, folder: string)
  task.step("waiting")

  local result = commands.run(plan.command(own, folder), LONG_MS)

  if result.exitCode ~= 0 then
    commands.fail(engines.cause(result.stderr), commands.lastLine(result.stderr))
  end

  local deadline, steps = noctalia.nowMs() + READY_MS, 0

  while not answers(own.options.httpPort) do
    steps += 1

    local isRunning = steps % STEPS_PER_LOOK ~= 0 or M.state(own.engine) == "running"

    if not isRunning or noctalia.nowMs() > deadline then
      tellWhy(task, own.engine)
      commands.fail("start", noctalia.tr(if isRunning then "reason.silent" else "reason.stopped"))
    end

    flow.sleep(STEP_MS)
  end
end

-- The browsers with saved logins.
function M.volumes(name: plan.EngineName): { string }
  local found: { string } = {}
  local result = commands.run({ name, "volume", "ls", "--format={{.Name}}", "--filter=name=neko-" })

  for volume in string.gmatch(result.stdout, "[^\n]+") do
    local image = plan.ofVolume(volume)

    if image then
      table.insert(found, image.id)
    end
  end

  table.sort(found)

  return found
end

return table.freeze(M)
