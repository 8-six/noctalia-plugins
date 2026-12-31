--!strict
-- Opens and closes the room. What can be known before the old room ends is checked before.

local commands = require("./commands.luau")
local engine = require("./engine.luau")
local files = require("../lib/files.luau")
local gpu = require("./gpu.luau")
local images = require("../lib/images.luau")
local options = require("../lib/options.luau")
local password = require("../lib/password.luau")
local plan = require("../lib/plan.luau")
local ports = require("../lib/ports.luau")
local room = require("../lib/room.luau")
local storage = require("../shared/storage.luau")
local tailnet = require("../lib/tailnet.luau")
local tailscale = require("./tailscale.luau")

type Passwords = { admin: string, guest: string }

-- What a room needs besides its container.
type Draft = { own: plan.Plan, folder: string, page: tailnet.Page?, alone: tailnet.Reason? }

local OLD_LOGINS = "neko" -- where the command of the toolbox saves them, in the data folder of the user

local M = {}

local function because(reason: string): string
  return noctalia.tr(`reason.{reason}`)
end

function M.machine(): string
  return noctalia.string.trim(commands.run({ "uname", "-m" }).stdout)
end

local function newPassword(): string
  local output = commands.output({ "od", "-An", "-v", "-tu1", `-N{password.BYTES}`, "/dev/urandom" }, "unknown")
  local bytes: { number } = {}

  for byte in string.gmatch(output, "%d+") do
    table.insert(bytes, tonumber(byte) :: number)
  end

  return password.of(bytes)
end

-- Made once, for whoever does not set their own.
local function passwords(): Passwords
  local known = storage.read(files.PASSWORDS)

  if type(known) == "table" and type(known.admin) == "string" and type(known.guest) == "string" then
    return known
  end

  local made = { admin = newPassword(), guest = newPassword() }
  storage.write(files.PASSWORDS, made)

  return made
end

local function readOptions(): options.Options
  local own = options.read(noctalia.getConfig)

  if own.adminPassword == "" or own.guestPassword == "" then
    local made = passwords()
    own.adminPassword = if own.adminPassword == "" then made.admin else own.adminPassword
    own.guestPassword = if own.guestPassword == "" then made.guest else own.guestPassword
  end

  local variable = options.badVariable(own)

  if variable then
    commands.fail("settings", noctalia.tr("reason.variable", { name = variable }))
  elseif options.hasSamePasswords(own) then
    commands.fail("settings", because("same_passwords"))
  end

  return own
end

function M.isPortTaken(kind: "tcp" | "udp", address: string, port: number): boolean
  local tables: { string } = {}

  for _, name in { kind, `{kind}6` } do
    table.insert(tables, noctalia.readFile(`/proc/net/{name}`) or "")
  end

  return ports.isTaken(tables, kind, address, port)
end

local function findEncoder(own: options.Options, name: plan.EngineName, image: images.Image): string?
  if own.gpu == "off" then
    return nil
  end

  local encoder, reason = nil :: string?, "gpu_image"

  if images.canUseNvidia(image, M.machine()) then
    encoder, reason = gpu.find(name)
  end

  if encoder == nil and own.gpu == "nvidia" then
    commands.fail("gpu", because(reason :: string))
  end

  return encoder
end

local function findNode(own: options.Options): (tailnet.Node?, tailnet.Reason?)
  if own.tailscale == "off" then
    return nil, "tailscale_unwanted"
  end

  local node, reason = tailscale.find()

  if reason and own.tailscale == "on" then
    commands.fail("tailscale", because(reason))
  end

  return node, reason
end

local function checkPorts(own: plan.Plan)
  local media = own.address or "127.0.0.1"
  local wanted = {
    { kind = "tcp", address = "127.0.0.1", port = own.options.httpPort },
    { kind = "udp", address = media, port = own.options.webrtcPort },
  }

  for _, port in wanted do
    if M.isPortTaken(port.kind :: any, port.address, port.port) then
      commands.fail("port", noctalia.tr("reason.port", { port = port.port }))
    end
  end
end

local function draft(task: commands.Task, image: images.Image): Draft
  task.step("checking")

  local own = readOptions()

  if not images.runsOn(image, M.machine()) then
    commands.fail("architecture", M.machine())
  end

  local name = engine.ready(task, own.engine)
  local node, alone = findNode(own)
  local wanted: plan.Plan = {
    engine = name,
    image = image,
    options = own,
    encoder = findEncoder(own, name, image),
    address = if node then node.address else nil,
  }
  local folder = files.folder()

  if folder == nil then
    commands.fail("unknown", "no data folder")
  end

  local page: tailnet.Page? = if node
    then { host = node.host, port = own.httpsPort, target = `http://127.0.0.1:{own.httpPort}` }
    else nil

  return { own = wanted, folder = folder :: string, page = page, alone = alone }
end

local function checkPage(page: tailnet.Page)
  local conflict = tailscale.conflict(page)

  if conflict then
    commands.fail("port", noctalia.tr(`reason.{conflict}`, { port = page.port }))
  end
end

local function read(path: string): string?
  return if noctalia.fileExists(path) then noctalia.readFile(path) else nil
end

local function write(path: string, content: string)
  local isWritten, problem = noctalia.writeFile(path, content)

  if not isWritten then
    commands.fail("unknown", problem)
  end
end

local function oldLogins(image: images.Image): string?
  local data = noctalia.getenv("XDG_DATA_HOME") or ""
  local base = if string.sub(data, 1, 1) == "/" then data else noctalia.expandPath("~/.local/share")
  local folder = `{base}/{OLD_LOGINS}/{image.id}`
  local names = if noctalia.fileExists(folder) then noctalia.listDir(folder) else nil

  return if names and #names > 0 then folder else nil
end

-- What the container mounts. The folder is closed to others, so the files in it can be open.
local function writeFiles(task: commands.Task, wanted: Draft, settings: string)
  local own, folder = wanted.own, wanted.folder
  local written = { `{folder}/{plan.SETTINGS_FILE}` }
  task.step("preparing")
  commands.output({ "sh", "-c", [[mkdir -p "$1" && chmod 700 "$1"]], "sh", folder }, "unknown")

  if plan.profile(own) then
    local old = oldLogins(own.image)

    if old and not engine.hasVolume(own.engine, plan.volume(own.image)) then
      engine.import(task, own, old)
    end

    table.insert(written, `{folder}/{plan.POLICIES_FILE}`)
    write(written[2], plan.policies(engine.prepare(own)))
  end

  write(written[1], settings)
  commands.output({ "chmod", "644", table.unpack(written) }, "unknown")
end

local function removeAll(name: plan.EngineName, earlier: room.Record?)
  if earlier and earlier.engine ~= name then
    engine.remove(earlier.engine)
  end

  engine.remove(name)
end

local function record(wanted: Draft, imageId: string, stamp: string): room.Record
  local own = wanted.own

  return {
    engine = own.engine,
    image = own.image.id,
    reference = plan.reference(own),
    imageId = imageId,
    usesNvidia = plan.usesNvidia(own),
    savesLogins = plan.profile(own) ~= nil,
    httpPort = own.options.httpPort,
    webrtcPort = own.options.webrtcPort,
    shared = nil,
    alone = wanted.alone,
    aloneLine = nil,
    isBlocked = false,
    stamp = stamp,
  }
end

-- Until the container has the port, the port may belong to another program, so this comes last.
local function publish(task: commands.Task, wanted: Draft, opened: room.Record)
  local page = wanted.page

  if page == nil then
    return
  end

  -- Written first, so that closing cleans up after a failure too.
  tailscale.keep({ page })

  local reason, line = tailscale.serve(task, page)

  if reason == nil then
    opened.shared = `https://{page.host}:{page.port}`
    opened.isBlocked = tailscale.isBlocked(opened.engine, opened.webrtcPort)
  else
    opened.alone, opened.aloneLine = reason, line
  end
end

function M.record(): room.Record?
  local known = storage.read(files.ROOM)

  return if room.of(known) then known else nil
end

local function save(opened: room.Record)
  local isWritten, problem = storage.write(files.ROOM, opened)

  if not isWritten then
    commands.fail("unknown", problem)
  end
end

local function forget()
  local folder = noctalia.pluginDataDir()

  if folder and noctalia.fileExists(`{folder}/{files.ROOM}`) then
    noctalia.removeFile(`{folder}/{files.ROOM}`)
  end
end

-- The firewall lets the video through now.
function M.unblock()
  local opened = M.record()

  if opened then
    opened.isBlocked = false
    save(opened)
  end
end

-- Everything that can be in the way, before anything changes.
local function checkPlaces(wanted: Draft, isRunning: boolean)
  if not isRunning then
    checkPorts(wanted.own)
  end

  if wanted.page then
    checkPage(wanted.page)
  end
end

local function findImage(task: commands.Task, own: plan.Plan, wantsNewest: boolean): string
  local reference = plan.reference(own)
  local found = engine.image(own.engine, reference)

  if found == nil or wantsNewest then
    engine.pull(task, own.engine, reference)
    found = engine.image(own.engine, reference)
  end

  if found == nil then
    commands.fail("download", reference)
  end

  return (found :: engine.Local).id
end

-- Whether the room runs with exactly this already.
local function isSame(folder: string, stamp: string, settings: string): boolean
  local earlier = M.record()

  return earlier ~= nil and earlier.stamp == stamp and read(`{folder}/{plan.SETTINGS_FILE}`) == settings
end

-- What an update replaced takes gigabytes, and nothing uses it again. Another container may, and then it stays.
local function removeReplaced(earlier: room.Record, opened: room.Record)
  local isSamePlace = earlier.engine == opened.engine and earlier.reference == opened.reference

  if isSamePlace and earlier.imageId ~= opened.imageId then
    pcall(engine.removeImage, opened.engine, earlier.imageId)
  end
end

-- The room stays when nothing about it has changed.
function M.open(task: commands.Task, image: images.Image, wantsNewest: boolean)
  local wanted = draft(task, image)
  local own, folder = wanted.own, wanted.folder
  local earlier = M.record()
  local isRunning = engine.state(own.engine) == "running"
  checkPlaces(wanted, isRunning or earlier ~= nil and earlier.engine ~= own.engine)

  local id = findImage(task, own, wantsNewest)
  local settings = noctalia.json.encode(plan.settings(own), true) or ""
  local stamp = `{id}\n{table.concat(plan.command(own, folder), "\n")}`

  if not isRunning or not isSame(folder, stamp, settings) then
    task.step("closing")
    tailscale.releaseAll()
    removeAll(own.engine, earlier)
    forget()
    writeFiles(task, wanted, settings) -- the old browser may have been using the same logins
    engine.start(task, own, folder)
  end

  local opened = record(wanted, id, stamp)
  publish(task, wanted, opened)
  save(opened)

  if earlier then
    removeReplaced(earlier, opened)
  end

  if wanted.page and opened.shared == nil and own.options.tailscale == "on" then
    commands.fail("tailscale", opened.aloneLine)
  end
end

function M.close(task: commands.Task)
  task.step("closing")

  local earlier = M.record()
  local isReleased = tailscale.releaseAll()

  if earlier then
    engine.remove(earlier.engine)
  end

  forget()

  if not isReleased then
    commands.fail("tailscale", because("tailscale_kept"))
  end
end

return table.freeze(M)
