--!strict

local testing = require("../../.tools/testing.luau")

local room = require("../lib/room.luau")

local METRICS = [[
# HELP process_start_time_seconds Start time of the process.
process_start_time_seconds 1.7e+09
neko_webrtc_bytes_sent{session_id="ana-lima-a1b2c",transport="ice"} 3000
neko_webrtc_bytes_sent{session_id="ana-lima-a1b2c",transport="sctp"} 7
neko_webrtc_bytes_sent{session_id="bia-d3e4f",transport="ice"} 1e+06
neko_webrtc_connection_state{session_id="bia-d3e4f"} 5
neko_webrtc_connection_state{session_id="ana-lima-a1b2c"} 5
neko_webrtc_connection_state{session_id="caio-g5h6i"} 1
]]

local STATE = {
  image = "ghcr.io/m1k1o/neko/nvidia-google-chrome:3",
  uses_nvidia = true,
  urls = { "https://desktop.example.ts.net:8443", "http://localhost:8080", "file:///etc/passwd" },
  notes = { "GPU off: a reason" },
}

local found = room.of(STATE) :: room.Room
testing.check("the image has no registry, version or GPU", found.image, "google-chrome")
testing.check("an address that is not a page is left out", #found.urls, 2)
testing.check("the first address is for others", room.shared(found), "https://desktop.example.ts.net:8443")
testing.check("a file that only has old pages is no room", room.of({ image = "", urls = {} }), nil)
testing.check("a file that is not an object is no room", room.of("x"), nil)

local alone = room.of({ image = "x/firefox:3", urls = { "http://localhost:8080" } }) :: room.Room
testing.check("this computer's address is not for others", room.shared(alone), nil)

testing.check("the numbers are of Neko", room.count(found, METRICS), true)
local people = found.people :: { room.Person }
testing.check("who left is not there", #people, 2)
testing.check("a name loses only the random word", { people[1].name, people[2].name }, { "ana-lima", "bia" })
testing.check("the video counts, and the messages do not", people[1].sent, 3000)
testing.check("the room has a start", found.startedAt, 1.7e9)
testing.check("other numbers are not of Neko", room.count(alone, "\ngo_goroutines 4\n"), false)

local later = room.of(STATE) :: room.Room
room.count(later, (string.gsub(METRICS, "} 3000", "} 5000")))
room.measure(later, found, 2)
testing.check("a speed is per second", (later.people :: { room.Person })[1].speed, 1000)
testing.check("nobody is new", room.arrived(later, found), {})
testing.check("everybody is new in an empty room", room.arrived(found, room.empty("on")), { "ana-lima", "bia" })

testing.check("an update to download", room.update("x\nUpdate: available, run neko update\n"), "available")
testing.check("an update to restart into", room.update("x\nUpdate: downloaded, run neko up\n"), "downloaded")
testing.check("no answer is no update", room.update("x\nUpdate: unknown, no route\n"), nil)

local working = room.empty("off")
room.append(working, "\27[1mTrying\27[0m to pull\r")
room.append(working, "   ")
testing.check("a line has no colors, and an empty one is left out", working.lines, { "Trying to pull" })

room.append(working, "Copying blob sha256:0123456789abcdef0123")
testing.check("a digest is short", working.lines[2], "Copying blob sha256:0123456789ab")

local cases = {
  { "neko: not installed: podman", "podman" },
  { "neko: lock /x: another neko command is running; wait for it to finish", "locked" },
  { "neko: tailscale serve already uses this port: 8443; choose another https_port", "port" },
  { "neko: /x/neko.conf:4: gpu: invalid value", "conf" },
  { "neko: podman pull: exit status 125", "download" },
  { "neko: neko stopped while starting; see neko logs", "start" },
  { "neko: no image for arm64: opera", "architecture" },
  { "neko: not connected to a tailnet; run tailscale up", "tailscale" },
  { "neko: something else", "unknown" },
}

for _, case in cases do
  testing.check(`"{case[1]}" is {case[2]}`, room.problem({ "Copying blob", case[1] }).cause, case[2])
end

testing.check("without a line of neko, the last one tells", room.problem({ "a", "b" }).line, "b")

local diagnosis = room.diagnosis([[
Podman     ok
neko.conf  ok
NVIDIA     no NVIDIA device
in Podman
Ports      http_port: in use

ufw needs this rule once, which only root can check:
  pkexec ufw allow in on tailscale0 to any port 59000 proto udp
]])
testing.check("each check has a line", #diagnosis.checks, 4)
testing.check("a reason can go on in the next line", diagnosis.checks[3].detail, "no NVIDIA device in Podman")
testing.check(
  "the GPU is optional",
  { diagnosis.checks[3].isOptional, diagnosis.checks[4].isOptional },
  { true, false }
)
testing.check("the rule is a command", diagnosis.fix, "pkexec ufw allow in on tailscale0 to any port 59000 proto udp")

testing.check("two words give two letters", room.initials("ana-lima"), "AL")
testing.check("a number tells people apart", room.initials("guest-02"), "G02")
testing.check(
  "an invitation has the link and the password as they are",
  room.invitation("{link} with {password}, {name}", "https://a.example.com", "50%1"),
  "https://a.example.com with 50%1, {name}"
)
testing.check("no password, no invitation with one", room.invitation("{link} {password}", "a", nil), nil)
testing.check("an invitation may leave the password out", room.invitation("See {link}", "a", nil), "See a")
testing.check("one word gives its first two", room.initials("bia"), "BI")

testing.finish()
