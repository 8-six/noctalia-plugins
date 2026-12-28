--!strict
-- The processes, from /proc/<pid>/stat and `ps`.

export type Process = {
  pid: number,
  start: string, -- when it started, in clock ticks: with the pid, it tells a process from a later one
  name: string,
  app: string, -- the program it belongs to, shared by the helpers of one app
  command: string,
  user: string,
  threads: number,
  memory: number, -- bytes
  cpu: number, -- share of the whole processor since the last reading
}

export type Clock = { ticksPerSecond: number, pageBytes: number }
export type TicksById = { [string]: number? }

-- `ticks` is what each process has spent so far. The next reading compares with it.
export type Reading = { processes: { Process }, threadCount: number, ticks: TicksById }

type Owner = { user: string, command: string }

local SEPARATOR = "="
-- One snapshot of all of them. `ps` only adds what the stat files lack. It is a constant: nothing from outside goes in.
local SCRIPT = `cat /proc/[0-9]*/stat 2>/dev/null; echo {SEPARATOR}; exec ps -ww -eo pid=,user:24=,args:300=`
local KERNEL_THREAD = 0x00200000
local NAME_LIMIT = 15 -- letters the kernel keeps of a name
local COMMAND_LIMIT = 160
local LINES = 20 -- of one call of a reader
local DEFAULT_CLOCK: Clock = { ticksPerSecond = 100, pageBytes = 4096 }

-- proc_pid_stat(5): pid, name, then flags, user and system ticks, threads, start and resident pages. Backtracking is slow
-- in the host. So the name grows from its start, though it can have
-- parentheses, and the match goes to the end of the line, or the next one is tried at each number that is left.
local SKIP = "%S+ "
local STAT = "(%d+) %(([^\n]-)%) %a "
  .. string.rep(SKIP, 5)
  .. "(%d+) "
  .. string.rep(SKIP, 4)
  .. "(%d+) (%d+) "
  .. string.rep(SKIP, 4)
  .. "(%d+) %S+ (%d+) %S+ (%d+)[^\n]*"

local INTERPRETERS: { [string]: boolean? } = {
  bash = true,
  bun = true,
  deno = true,
  fish = true,
  java = true,
  node = true,
  perl = true,
  python = true,
  ruby = true,
  sh = true,
  zsh = true,
}

local M = { COMMAND = table.freeze({ "sh", "-c", SCRIPT }) :: { string }, DEFAULT_CLOCK = DEFAULT_CLOCK }

-- From `getconf -a`.
function M.clock(settings: string): Clock
  return {
    ticksPerSecond = tonumber(string.match(settings, "%f[%w]CLK_TCK%s+(%d+)")) or DEFAULT_CLOCK.ticksPerSecond,
    pageBytes = tonumber(string.match(settings, "%f[%w]PAGESIZE%s+(%d+)")) or DEFAULT_CLOCK.pageBytes,
  }
end

local function basename(path: string): string?
  return string.match(path, "([^/]+)/?$")
end

-- The program behind a command line, or `name` when the line does not tell.
function M.appName(command: string, name: string): string
  if string.find(command, "^%[") then
    return name
  end

  local words = string.split(command, " ")
  local program = basename(words[1]) or name
  program = string.gsub(program, "^[%-%.]", "")
  program = string.gsub(program, "%-wrapped$", "")
  program = string.gsub(program, ":$", "")

  local language = string.gsub(program, "[%d%.]+$", "")
  local script = words[2]

  if INTERPRETERS[language] and script and string.sub(script, 1, 1) ~= "-" then
    return basename(script) or program
  end

  return if program == "" then name else program
end

-- The kernel cuts long names, and the wrappers of Nix rename theirs.
local function fullName(name: string, app: string): string
  local isCut = #name == NAME_LIMIT and string.sub(app, 1, NAME_LIMIT) == name

  return if isCut or string.find(name, "-wrap", 1, true) then app else name
end

local function count(digits: string?): number
  return tonumber(digits or "") or 0
end

-- Reads what COMMAND printed, a few lines per call, and answers once all of it is read: hundreds of processes do not fit
-- in one callback. `before` has the ticks of the last reading, `seconds` ago: a process that is not in it starts at zero.
function M.reader(output: string, clock: Clock, before: TicksById, seconds: number, coreCount: number): () -> Reading?
  local parts = string.split(output, `\n{SEPARATOR}\n`)
  local nextOwner = string.gmatch(`\n{parts[2] or ""}`, "\n%s*(%d+)%s+(%S+)%s+([^\n]*)")
  local nextStat = string.gmatch(parts[1], STAT)
  local ownerByPid: { [string]: Owner? } = {}
  local reading: Reading = { processes = {}, threadCount = 0, ticks = {} }
  local available = clock.ticksPerSecond * seconds * math.max(coreCount, 1)
  local hasOwners = false

  -- Both say whether there was a line.
  local function readOwner(): boolean
    local pid, user, command = nextOwner()

    if pid and user and command then
      ownerByPid[pid] = { user = user, command = command }
    end

    return pid ~= nil
  end

  local function readStat(): boolean
    local pid, name, flags, userTicks, systemTicks, threadDigits, start, pages = nextStat()
    local owner = if pid then ownerByPid[pid] else nil

    -- A process that ended before `ps` ran has no owner.
    if pid == nil or owner == nil or name == nil or start == nil or bit32.btest(count(flags), KERNEL_THREAD) then
      return pid ~= nil
    end

    local id = `{pid}:{start}`
    local spent = count(userTicks) + count(systemTicks)
    local last = before[id]
    local app = M.appName(owner.command, name)
    local threads = count(threadDigits)

    reading.ticks[id] = spent
    reading.threadCount += threads
    table.insert(reading.processes, {
      pid = count(pid),
      start = start,
      name = fullName(name, app),
      app = app,
      command = string.sub(owner.command, 1, COMMAND_LIMIT),
      user = owner.user,
      threads = threads,
      memory = count(pages) * clock.pageBytes,
      cpu = if last and available > 0 then math.max(spent - last, 0) / available else 0,
    })

    return true
  end

  return function()
    for _ = 1, LINES do
      if not hasOwners then
        hasOwners = not readOwner()
      elseif not readStat() then
        return reading
      end
    end

    return nil
  end
end

-- The start of the process that has the pid now, from its stat file.
function M.startOf(stat: string): string?
  local _, _, _, _, _, _, start = string.match(stat, STAT)

  return start
end

return table.freeze(M)
