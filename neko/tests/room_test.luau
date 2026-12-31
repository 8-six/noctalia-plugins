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
  engine = "podman",
  image = "google-chrome",
  reference = "ghcr.io/m1k1o/neko/nvidia-google-chrome:3",
  imageId = "1",
  usesNvidia = true,
  savesLogins = false,
  httpPort = 8080,
  webrtcPort = 59000,
  isBlocked = false,
  stamp = "NEKO_TOKEN=made-up",
}

local found = room.of(STATE) :: room.Room
local record = found.record :: room.Record
testing.check("the room has its browser", found.image, "google-chrome")
testing.check("other plugins do not see the environment", record.stamp, "")
testing.check("this computer has an address of its own", room.localUrl(record), "http://localhost:8080")
testing.check("a file without a room is no room", room.of({}), nil)
testing.check("a browser that does not exist is no room", room.of({ image = "netscape", stamp = "" }), nil)
testing.check("a file that is not an object is no room", room.of("x"), nil)

local alone = room.of(STATE) :: room.Room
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

local working = room.empty("off")
room.append(working, "\27[1mTrying\27[0m to pull\r")
room.append(working, "   ")
testing.check("a line has no colors, and an empty one is left out", working.lines, { "Trying to pull" })

room.append(working, "Copying blob sha256:0123456789abcdef0123")
testing.check("a digest is short", working.lines[2], "Copying blob sha256:0123456789ab")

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

local empty = room.empty("on")
testing.check("without numbers nothing closes", room.closesAt(empty, 1000, 60), nil)
empty.people = {}
testing.check("an empty room closes after its minutes", room.closesAt(empty, 1000, 2), 121000)
testing.check("zero keeps it open", room.closesAt(empty, 1000, 0), nil)
testing.check("with people it stays", room.closesAt(found, 1000, 60), nil)

testing.finish()
