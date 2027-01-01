--!strict

local testing = require("../../.tools/testing.luau")

local progress = require("../lib/progress.luau")
local shell = require("../lib/shell.luau")

local check = testing.check

-- As the libraries of ABRoot 2.6 write into a file.
local BARS = "\27[?25l\27[1G\27[2K\27[39maaaaaaaaaaaa [15 MB/300 MB]\27[0m \27[1;39m■\27[0m   \27[97m  5%\27[0m \n"
  .. "\27[39mcccccccccccc [900 B/900 B]\27[0m \27[1;39m■\27[0m \27[32m100%\27[0m \n"
  .. "\27[1G\27[2K\27[1A\27[2K\27[39maaaaaaaaaaaa [0.6 GB/1.2 GB]\27[0m \27[1;39m■■\27[0m   \27[97m 50%\27[0m \n"
local SYNC = "\27[?25l\r\27[96mSync in progress\27[0m \27[97m 0\27[0m\27[90m/30\27[0m \27[97m  0%\27[0m"
  .. "\r\27[96mSyncing <lib/libfoo3.so \27[0m \27[97m12\27[0m\27[90m/30\27[0m ▉ \27[97m 40%\27[0m \27[90m· 0s\27[0m"
local OLD = "2026-12-30 12 09:00:00: [Stage 0] -------- ABSystemRunOperation\n"
local LOG = OLD
  .. "2026-12-31 12 23:59:50: [Stage 0] -------- ABSystemRunOperation\n"
  .. "2026-12-31 12 23:59:52: [Stage 3] -------- ABSystemRunOperation\n"
  .. "2026-12-31 12 23:59:52: pullImageWithProgressbar:info:running...\n"

local function system(output: string, log: string, isRunning: boolean): progress.System?
  return progress.system(progress.clean(output), progress.clean(log), isRunning)
end

check("files by path", shell.parts("\30/a\nSome\n\n\30/b\n\30log\nx"), { ["/a"] = "Some\n\n", ["/b"] = "", log = "x" })
check("lines", progress.lines("a\nb\n"), { "a", "b" })
check("no lines", progress.lines(""), {})
check("a command", shell.command("script", "name", { "a", "b" }), { "sh", "-c", "script", "name", "a", "b" })
check("colors and what was replaced are gone", progress.clean("\27[31ma\27[0m\r b\r\n\n  \nc  "), { " b", "c" })
check("the end of a list", progress.last({ "a", "b", "c" }, 2), { "b", "c" })

local downloading = system(BARS, LOG, true)
assert(downloading, "an operation")
check("the step", progress.STEPS[downloading.step], "download")
check("the steps before it", downloading.seconds, { 2 })
check("when it started", downloading.startedAt, 86392)
check("the layers", downloading.download, { bytes = 600000900, total = 1200000900, layers = 2, ended = 1 })
check("only the last operation, and its layers", #downloading.lines, 5)
check("the last of a layer", downloading.lines[4].text, "aaaaaaaaaaaa [0.6 GB/1.2 GB]")
check("a line", downloading.lines[3], { time = "23:59:52", text = "pullImageWithProgressbar:info:running..." })

local writing = system(BARS .. SYNC, LOG .. "2027-01-01 1 00:01:00: [Stage 4] -------- x\n", true)
assert(writing, "an operation")
check("past midnight", writing.seconds, { 2, 68 })
check("the files", writing.copy, { files = 12, total = 30 })
check("the file", writing.activity, "lib/libfoo3.so")
check("the bar of the files", writing.lines[#writing.lines].text, "Syncing <lib/libfoo3.so 12/30")
check("since midnight", progress.since(86399, "00:00:03"), 4)
check("how far", progress.share(writing), 0.4)

local ended = system("", LOG .. "2027-01-01 1 00:01:00: [Stage 9] x\n2027-01-01 1 00:01:05: end\n", false)
assert(ended, "an operation")
check("all steps", ended.seconds, { 2, 68, 0, 5 })
check("nothing goes on", ended.startedAt, nil)
check("no operation", system("", "2026-12-31 12 10:00:00: NewLogFile:info:running...\n", true), nil)

local id, count = progress.app({ "Updating org.a.A/x86_64/stable", "Updating app/org.b.B/x86_64/stable" })
check("the app", id, "org.b.B")
check("how many", count, 2)
check("an error", progress.isError("E: Failed to fetch"), true)
check("one of ABRoot", progress.isError("ABSystem.RunOperation:err(3.500000):no space"), true)
check("no error", progress.isError("Setting up liberror-perl"), false)

testing.finish()
