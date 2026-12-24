--!strict

local testing = require("../../.tools/testing.luau")

local abroot = require("../lib/abroot.luau")

local check = testing.check

local CHECKING = "\27[30;46m\27[30;46m INFO \27[0m\27[0m \27[96m\27[96mChecking for system updates...\27[0m\27[0m\n"
local NONE = "\27[30;46m\27[30;46m INFO \27[0m\27[0m \27[96m\27[96mNo update available.\27[0m\27[0m\n"
local FOUND = "\27[30;46m\27[30;46m INFO \27[0m\27[0m \27[96m\27[96mThere is an update for your system.\27[0m\27[0m\n"
local ERROR = "\27[30;101m  ERROR  \27[0m \27[91mno route to host\27[0m\n"

check("an update is found", abroot.hasUpdate(0, CHECKING .. FOUND), true)
check("an update counts when the list of packages fails after it", abroot.hasUpdate(1, CHECKING .. FOUND), true)
check("updates of added packages count", abroot.hasUpdate(0, CHECKING .. NONE), true)
check("no update has the exit code of an error", abroot.hasUpdate(1, CHECKING .. NONE .. NONE), false)
check("an error is not an answer", abroot.hasUpdate(1, CHECKING .. ERROR), nil)
check("silence is not an answer", abroot.hasUpdate(127, ""), nil)

check("a failure is ABRoot's own words", abroot.failure(CHECKING .. ERROR), "no route to host")
check("the last error is the one", abroot.failure(ERROR .. "  ERROR   disk full\n"), "disk full")
check("no error, no failure", abroot.failure(CHECKING), nil)

check("a time in UTC", abroot.unixTime("2026-12-01T00:00:00Z"), 1796083200)
check("a time with an offset and a fraction", abroot.unixTime("2026-11-30T21:00:00.123456-03:00"), 1796083200)
check("not a time", abroot.unixTime("yesterday"), nil)

check(
  "the version in use",
  abroot.version({
    present = "vos-a",
    future = "vos-b",
    abimage = { digest = "sha256:5a60", timestamp = "2026-12-01T00:00:00Z", image = "ghcr.io/vanilla-os/desktop:main" },
  }),
  {
    root = "A",
    digest = "sha256:5a60",
    installedAt = 1796083200,
  }
)
check(
  "what was changed in the system",
  abroot.system({ kargs = " quiet splash\n", pkgsAdd = { "htop" }, pkgsUnstg = { "htop" } }, "6.12.1"),
  { kernel = "6.12.1", arguments = "quiet splash", added = { "htop" }, removed = {}, pending = { "htop" } }
)
check("another answer is no version", abroot.version({ error = "no root" }), nil)

check("VSO's schedule", abroot.schedule({ updates = { schedule = "weekly", smart = true } }), "weekly")
check("a configuration without it", abroot.schedule({ updates = 3 }), nil)

testing.finish()
