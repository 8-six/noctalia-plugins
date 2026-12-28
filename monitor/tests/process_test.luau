--!strict

local testing = require("../../.tools/testing.luau")

local process = require("../lib/process.luau")

local check = testing.check

-- The fields of /proc/<pid>/stat: 8 spare ones apart, the ones the plugin reads differ.
local function stat(pid: number, name: string, flags: number, ticks: number, start: number): string
  return `{pid} ({name}) S 1 1 1 0 -1 {flags} 0 0 0 0 {ticks} 5 0 0 20 0 3 0 {start} 9999 10 18446744073709551615`
end

local STATS = table.concat({
  stat(10, "firefox", 0, 95, 700),
  stat(11, "Web Co (x) y", 0, 5, 701),
  stat(2, "kthreadd", 0x00200000, 0, 0),
  stat(12, "gone", 0, 5, 702),
}, "\n")
local LISTING = [[
     10 ana                      /usr/lib/firefox/firefox
     11 ana                      /usr/lib/firefox/firefox -contentproc
      2 root                     [kthreadd]
]]

local function read(
  output: string,
  clock: process.Clock,
  before: process.TicksById,
  seconds: number,
  cores: number
): process.Reading
  local step = process.reader(output, clock, before, seconds, cores)
  local reading: process.Reading? = step()

  while reading == nil do
    reading = step()
  end

  return assert(reading, "the loop ends with one")
end

local clock = { ticksPerSecond = 100, pageBytes = 4096 }
local reading = read(`{STATS}\n=\n{LISTING}`, clock, { ["10:700"] = 60 }, 2, 4)
local first, second = reading.processes[1], reading.processes[2]

check("neither the kernel's threads nor what ended is listed", #reading.processes, 2)
check("threads of the listed ones", reading.threadCount, 6)
check("40 ticks in 2 s of 4 cores", first.cpu, 0.05)
check("resident memory", first.memory, 40960)
check("a process seen for the first time starts at zero", second.cpu, 0)
check("a name can have parentheses", second.name, "Web Co (x) y")
check("a helper belongs to its app", second.app, "firefox")
check("the next reading compares with this one", reading.ticks, { ["10:700"] = 100, ["11:701"] = 10 })

local session = read(`{stat(30, "(sd-pam)", 0, 0, 1)}\n=\n30 ana (sd-pam)\n`, clock, {}, 1, 1)
check("a name in parentheses", session.processes[1].name, "(sd-pam)")

local many: { string }, listing: { string } = {}, {}

for pid = 1, 500 do
  many[pid] = stat(pid, "worker", 0, 0, pid)
  listing[pid] = `{pid} ana /usr/bin/worker`
end

local output = `{table.concat(many, "\n")}\n=\n{table.concat(listing, "\n")}\n`
check("one call reads only a part", process.reader(output, clock, {}, 1, 1)(), nil)
check("all of them in the end", #read(output, clock, {}, 1, 1).processes, 500)

check("a pid used again has another start", process.startOf(stat(10, "a) b", 0, 1, 900)), "900")
check("no process", process.startOf(""), nil)

check("a script is its own app", process.appName("/usr/bin/python3.12 /opt/tool/run.py --fast", "python3"), "run.py")
check("an option is not a script", process.appName("python3 -m http.server", "python3"), "python3")
check("a login shell", process.appName("-bash", "bash"), "bash")
check("a wrapper of Nix", process.appName("/nix/store/x/bin/.foot-wrapped", ".foot-wrapped"), "foot")
check("a title in place of the command", process.appName("postgres: checkpointer", "postgres"), "postgres")
check("no command line", process.appName("[kworker]", "kworker"), "kworker")

local long = read(`{stat(20, "xdg-desktop-por", 0, 0, 1)}\n=\n20 ana /usr/lib/xdg-desktop-portal\n`, clock, {}, 1, 1)
check("a name the kernel cut is whole again", long.processes[1].name, "xdg-desktop-portal")

check(
  "the clock of the system",
  process.clock("PAGESIZE 16384\nCLK_TCK 250\n"),
  { ticksPerSecond = 250, pageBytes = 16384 }
)
check("the usual clock", process.clock(""), { ticksPerSecond = 100, pageBytes = 4096 })

testing.finish()
