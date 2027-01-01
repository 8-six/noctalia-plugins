--!strict
-- What the container of a room gets: its arguments, the file with the settings of Neko and the policies of the browser.

local images = require("./images.luau")
local options = require("./options.luau")

export type EngineName = "podman" | "docker"

export type Plan = {
  engine: EngineName,
  image: images.Image,
  options: options.Options,
  encoder: string?, -- of the GPU
  address: string?, -- of this computer in the tailnet
}

local LOOPBACK = "127.0.0.1"
local SETTINGS_FILE, POLICIES_FILE = "neko.yaml", "policies.json"

-- Neko recommends the first one from this driver on.
local ENCODERS = { new = "nvautogpuh264enc", old = "nvh264enc", since = 590 }
local FRAME_RATE = 30

-- From https://neko.m1k1o.net/docs/v3/installation/examples#nvidia, with the frame rate of the screen.
-- The rate control stays out: GStreamer 1.24 and 1.26 name it differently, and a name that the encoder does not know leaves
-- the screen black. Without it the rate varies, up to the maximum.
local PIPELINE = table.concat({
  "ximagesrc display-name={display} show-pointer=true use-damage=false",
  "video/x-raw,framerate=RATE/1",
  "cudaupload",
  "cudaconvert",
  "queue",
  "video/x-raw(memory:CUDAMemory),format=NV12",
  "ENCODER name=encoder preset=2 gop-size=RATE spatial-aq=true temporal-aq=true"
    .. " bitrate=4096 max-bitrate=4096 vbv-buffer-size=4096",
  "h264parse config-interval=-1",
  "video/x-h264,stream-format=byte-stream",
  "appsink name=appsink",
}, " ! ")

local M = {
  -- The `neko` command of the toolbox uses both, so its room is this one.
  CONTAINER = "neko",
  LABEL = "toolbox=neko",
  SETTINGS_FILE = SETTINGS_FILE,
  POLICIES_FILE = POLICIES_FILE,
  -- The browser is user 1000 in every image, and with Podman that is whoever started it.
  PODMAN_USER = "--userns=keep-id:uid=1000,gid=1000",
}

function M.usesNvidia(plan: Plan): boolean
  return plan.encoder ~= nil
end

function M.reference(plan: Plan): string
  return images.reference(plan.image, M.usesNvidia(plan))
end

-- Where the logins go in the container. nil when they are not saved.
function M.profile(plan: Plan): string?
  return if plan.options.savesLogins and plan.image.policy then images.profile(plan.image, M.usesNvidia(plan)) else nil
end

-- The volume with the saved logins of a browser.
function M.volume(image: images.Image): string
  return `neko-{image.id}`
end

-- The browser of a volume.
function M.ofVolume(name: string): images.Image?
  return images.find(string.match(name, "^neko%-(.+)$"))
end

local function gpu(engine: EngineName): { string }
  return if engine == "podman"
    then { "--device=nvidia.com/gpu=all" }
    else { "--gpus=all", "--env=NVIDIA_DRIVER_CAPABILITIES=all" }
end

-- Starts the room. `folder` has the two files. The process manager of Neko starts as root in the container.
function M.command(plan: Plan, folder: string): { string }
  local own = plan.options
  local media = plan.address or LOOPBACK
  local command = {
    plan.engine :: string,
    "run",
    "--detach",
    "--pull=never",
    `--name={M.CONTAINER}`,
    `--label={M.LABEL}`,
    "--hostname=neko", -- Chromium refuses a profile that another host has locked
    "--user=0:0",
    "--shm-size=2g",
    `--publish={LOOPBACK}:{own.httpPort}:8080`,
    -- WebRTC tells the browser this port, so it is the same on both sides.
    `--publish={media}:{own.webrtcPort}:{own.webrtcPort}/udp`,
    `--volume={folder}/{SETTINGS_FILE}:/etc/neko/neko.yaml:ro,Z`,
    `--env=NEKO_WEBRTC_UDPMUX={own.webrtcPort}`,
    `--env=NEKO_WEBRTC_NAT1TO1={media}`,
  }

  if plan.engine == "podman" then
    table.insert(command, M.PODMAN_USER)
  end

  if M.usesNvidia(plan) then
    table.move(gpu(plan.engine), 1, 2, #command + 1, command)
  end

  local profile = M.profile(plan)

  if profile then
    table.insert(command, `--volume={M.volume(plan.image)}:{profile}`)
    table.insert(command, `--volume={folder}/{POLICIES_FILE}:{plan.image.policy}:ro,Z`)
  end

  local names: { string } = {}

  for name in own.environment do
    table.insert(names, name)
  end

  table.sort(names)

  for _, name in names do
    table.insert(command, `--env={name}={own.environment[name]}`)
  end

  table.insert(command, M.reference(plan))

  return command
end

local function pipeline(encoder: string, screen: string?): string
  local rate = tonumber(string.match(screen or "", "@(%d+)$")) or 0
  local values = { RATE = tostring(if rate > 0 then rate else FRAME_RATE), ENCODER = encoder }

  return (string.gsub(PIPELINE, "%u%u%u+", values))
end

-- For the file that Neko reads. As variables, `inspect` would show the passwords. JSON is YAML too.
function M.settings(plan: Plan): { [string]: any }
  local own = plan.options
  local settings: { [string]: any } = {
    member = {
      provider = "multiuser",
      multiuser = { admin_password = own.adminPassword, user_password = own.guestPassword },
    },
    session = { locked_controls = not own.guestsControl },
  }

  if plan.encoder and not options.setsVideo(own) then
    local drawing = pipeline(plan.encoder, own.environment["NEKO_DESKTOP_SCREEN"])
    settings.capture = { video = { codec = "h264", pipeline = drawing } }
  end

  return settings
end

-- From what `nvidia-smi` says about its driver.
function M.encoder(version: string): string?
  local major = tonumber(string.match(version, "^%s*(%d+)%."))

  if major == nil then
    return nil
  end

  return if major >= ENCODERS.since then ENCODERS.new else ENCODERS.old
end

-- Changes only this key in the text. A JSON decoder would not tell an empty list from an empty object.
local function set(document: string, key: string, value: string, opening: string): string
  local name = `"{string.gsub(key, "%p", "%%%0")}"%s*:%s*`

  for _, pattern in { "%b{}", "%b[]", '"[^"]*"', "[%w%.%-]+" } do
    local first, last = string.find(document, name .. pattern)

    if first and last then
      return `{string.sub(document, 1, first - 1)}"{key}": {value}{string.sub(document, last + 1)}`
    end
  end

  local _, last = string.find(document, opening)

  return if last then `{string.sub(document, 1, last)}"{key}": {value}, {string.sub(document, last + 1)}` else document
end

-- The policies of the image without what forgets the logins. The rest stays: extensions and restrictions.
function M.policies(document: string): string
  local firefox = '"policies"%s*:%s*{'

  if not string.find(document, firefox) then
    document = set(document, "DefaultCookiesSetting", "1", "^%s*{")

    return set(document, "RestoreOnStartup", "1", "^%s*{")
  end

  document = string.gsub(document, '"SanitizeOnShutdown"%s*:%s*%b{}', function(switches: string): string
    return (string.gsub(switches, "true", "false"))
  end)
  document = string.gsub(document, '("places%.history%.enabled"%s*:%s*)false', "%1true")

  return set(document, "Homepage", '{"StartPage": "previous-session"}', firefox)
end

return table.freeze(M)
