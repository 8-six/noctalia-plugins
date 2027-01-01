--!strict

local images = require("../lib/images.luau")
local options = require("../lib/options.luau")
local password = require("../lib/password.luau")
local plan = require("../lib/plan.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local SETTINGS: { [string]: any } = {
  save_logins = true,
  admin_password = "made-up-admin",
  guest_password = "made-up-guest",
  http_port = 8080,
  webrtc_port = 59000,
  environment = { NEKO_DESKTOP_SCREEN = "1920x1080@60" },
}

local function settings(changed: { [string]: any }): options.Options
  return options.read(function(key)
    return if changed[key] ~= nil then changed[key] else SETTINGS[key]
  end)
end

local function room(id: string, engine: plan.EngineName, own: options.Options, encoder: string?): plan.Plan
  return {
    engine = engine,
    image = images.find(id) :: images.Image,
    options = own,
    encoder = encoder,
    address = nil,
  }
end

local function has(command: { string }, word: string): boolean
  return table.find(command, word) ~= nil
end

local own = settings({})
local podman = plan.command(room("firefox", "podman", own), "/data")
check("the engine comes first, the image last", { podman[1], podman[2], podman[#podman] }, {
  "podman",
  "run",
  "ghcr.io/m1k1o/neko/firefox:3",
})
check("only this computer reaches the page", has(podman, "--publish=127.0.0.1:8080:8080"), true)
check("without a tailnet, the video stays here too", has(podman, "--publish=127.0.0.1:59000:59000/udp"), true)
check("in Podman the browser is the user", has(podman, plan.PODMAN_USER), true)
check(
  "the logins have a volume",
  has(podman, "--volume=neko-firefox:/home/neko/.mozilla/firefox/profile.default"),
  true
)
check("a variable goes in", has(podman, "--env=NEKO_DESKTOP_SCREEN=1920x1080@60"), true)
check("no password is an argument", string.find(table.concat(podman, " "), "made%-up"), nil)

local docker = plan.command(room("google-chrome", "docker", own, "nvh264enc"), "/data")
check("Docker does not know the users of Podman", has(docker, plan.PODMAN_USER), false)
check("Docker has its own word for the GPU", has(docker, "--gpus=all"), true)
check(
  "the NVIDIA version of Chrome keeps its profile elsewhere",
  has(docker, "--volume=neko-google-chrome:/home/neko/.config/chromium"),
  true
)
check("the NVIDIA version is another image", docker[#docker], "ghcr.io/m1k1o/neko/nvidia-google-chrome:3")

local forgets = plan.command(room("firefox", "podman", settings({ save_logins = false })), "/data")
check("nothing is saved without the setting", string.find(table.concat(forgets, " "), "neko%-firefox"), nil)
check("a desktop has nothing to save", plan.profile(room("kde", "podman", own)), nil)

local reachable = room("firefox", "podman", own)
reachable.address = "100.64.0.1"
check("the video goes to the tailnet", has(plan.command(reachable, "/d"), "--env=NEKO_WEBRTC_NAT1TO1=100.64.0.1"), true)

check("a volume knows its browser", (plan.ofVolume("neko-microsoft-edge") :: images.Image).id, "microsoft-edge")
check("another volume has none", plan.ofVolume("neko-data"), nil)

local plain = plan.settings(room("firefox", "podman", own))
check("guests ask for the control", plain.session, { locked_controls = true })
check("without a GPU, Neko chooses the video", plain.capture, nil)

local drawn = plan.settings(room("firefox", "podman", own, "nvh264enc")).capture.video.pipeline
check("the video has the rate of the screen", string.find(drawn, "framerate=60/1", 1, true) ~= nil, true)
check("and the encoder", string.find(drawn, " nvh264enc name=encoder", 1, true) ~= nil, true)
check("and a limit of the rate", string.find(drawn, " max-bitrate=4096 ", 1, true) ~= nil, true)
check(
  "and no option that only one version has",
  string.find(drawn, "rc%-mode") or string.find(drawn, "rate%-control"),
  nil
)
check("and the words of Neko as they are", string.find(drawn, "memory:CUDAMemory),format=NV12", 1, true) ~= nil, true)
check("and the name that Neko fills in", string.find(drawn, "display-name={display}", 1, true) ~= nil, true)

local video = settings({ environment = { NEKO_CAPTURE_VIDEO_CODEC = "vp8" } })
check("own video settings win", plan.settings(room("firefox", "podman", video, "nvh264enc")).capture, nil)

check("a new driver", plan.encoder("590.12\n"), "nvautogpuh264enc")
check("an older one", plan.encoder("570.86.15\n"), "nvh264enc")
check("no driver", plan.encoder("NVIDIA-SMI has failed"), nil)

local firefox = plan.policies(
  [[{"policies": {"FlashPlugin": {}, "Homepage": {"Additional": [], "StartPage": "home"},]]
    .. [[ "Preferences": {"places.history.enabled": false},]]
    .. [[ "SanitizeOnShutdown": {"Cache": true, "Cookies": true}, "DisableTelemetry": true}}]]
)
check(
  "Firefox keeps its logins, and every other policy",
  firefox,
  [[{"policies": {"FlashPlugin": {}, "Homepage": {"StartPage": "previous-session"},]]
    .. [[ "Preferences": {"places.history.enabled": true},]]
    .. [[ "SanitizeOnShutdown": {"Cache": false, "Cookies": false}, "DisableTelemetry": true}}]]
)
check(
  "Chromium keeps them with other names",
  plan.policies([[{"DefaultCookiesSetting": 4, "URLBlocklist": ["file://*"]}]]),
  [[{"RestoreOnStartup": 1, "DefaultCookiesSetting": 1, "URLBlocklist": ["file://*"]}]]
)

check(
  "a variable of another setting is refused",
  options.badVariable(settings({ environment = { NEKO_BIND = "x" } })),
  "NEKO_BIND"
)
check(
  "nobody becomes an admin by a variable",
  options.badVariable(settings({ environment = { NEKO_MEMBER_PROVIDER = "noauth" } })),
  "NEKO_MEMBER_PROVIDER"
)
check("others are fine", options.badVariable(own), nil)
check(
  "one password for both is a mistake",
  options.hasSamePasswords(settings({ guest_password = "made-up-admin" })),
  true
)
check(
  "empty settings have defaults",
  options.read(function()
    return nil
  end).httpsPort,
  8443
)

local bytes: { number } = {}

for i = 1, password.BYTES do
  bytes[i] = i - 1
end

check("a password can be read out", password.of(bytes), "abcd-efgh-ijkm-npqr")
bytes[1] = 255
check("every byte has a letter", string.sub(password.of(bytes), 1, 1), "9")

testing.finish()
