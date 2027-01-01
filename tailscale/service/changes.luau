--!strict
-- Changes Tailscale, one thing at a time. What it refuses waits for the user to allow it, and then runs again.

local flow = require("../shared/flow.luau")
local log = require("../lib/log.luau")
local network = require("../lib/network.luau")
local operator = require("../shared/operator.luau")
local program = require("../shared/program.luau")
local programs = require("./programs.luau")
local reader = require("./reader.luau")
local session = require("./session.luau")

local DISMISSED = 126 -- of pkexec
local START = { "pkexec", "systemctl", "enable", "--now", "tailscaled" }
local ANYTHING = "."
local MAX_LINES = 6 -- of a refusal

type Work = { op: string, value: string?, body: () -> network.Problem?, after: (() -> ())? }

local refused: (() -> ())? = nil
local signingIn: program.Program? = nil

local M = {}

-- Runs a program that may wait for the user for longer than a minute. Returns the code it ended with, and what it said.
function M.follow(command: { string }, onStart: ((running: program.Program) -> ())?): (number, string)
  local event = flow.event()
  local lines: { string } = {}

  local running = program.start(event, command, ANYTHING, function(line)
    if #lines < MAX_LINES then
      table.insert(lines, line)
    end
  end)

  if running == nil then
    return -1, ""
  elseif onStart then
    onStart(running)
  end

  while running.isOpen do
    flow.wait(event)
  end

  return running.exitCode or -1, table.concat(lines, "\n")
end

-- `again` is what to run once the user has allowed it.
function M.refuse(op: string, problem: network.Problem, again: () -> ())
  refused = again
  session.current.problem = problem
  log.warn(`{op}: {problem.cause}`)

  -- From the launcher or a shortcut, nobody would see it.
  if not session.isPanelOpen then
    noctalia.notifyError(noctalia.tr(`problem.{problem.cause}.title`), noctalia.tr(`problem.{problem.cause}.advice`))
  end
end

-- Marks the work for the time it takes. `body` returns what went wrong, and `after` runs when nothing did.
local function run(work: Work)
  if session.current.busy then
    return
  end

  session.current.busy, session.current.busyValue, session.current.problem = work.op, work.value, nil
  session.publish()

  flow.run(function()
    local isFine, answer: any = pcall(work.body)
    local problem: network.Problem? = if isFine then answer else { cause = "unknown", line = "" }
    local current = session.current -- the state may have been read again meanwhile
    current.busy, current.busyValue = nil, nil

    if not isFine then
      log.error(tostring(answer))
    end

    if problem then
      M.refuse(work.op, problem, function()
        run(work)
      end)
    end

    session.publish()
    reader.askChoices()
    reader.ask()

    if problem == nil and work.after then
      work.after()
    end
  end)
end

function M.change(op: string, value: string?, command: { string })
  run({
    op = op,
    value = value,
    body = function()
      local result = programs.run(command)

      if result.timedOut then
        return { cause = "unknown", line = "" }
      end

      return if result.exitCode == 0 then nil else network.problem(`{result.stderr}\n{result.stdout}`)
    end,
  })
end

local function failure(code: number, said: string): network.Problem
  return if code == DISMISSED
    then { cause = "dismissed", line = "" }
    else { cause = "unknown", line = network.problem(said).line }
end

-- Through polkit, which shows the command that the password is for. `command` may have to wait for it.
local function ask(op: string, command: () -> { string }, after: (() -> ())?)
  run({
    op = op,
    after = after,
    body = function()
      local code, said = M.follow(command())

      return if code == 0 then nil else failure(code, said)
    end,
  })
end

local function allowing(): { string }
  return operator.allow(programs.preferences())
end

-- Tailscale remembers the operator, for each account.
function M.allow()
  local problem, again = session.current.problem, refused

  if problem and problem.cause == "dismissed" and again then
    again()
  else
    ask("allow", allowing, if problem and problem.cause == "denied" then again else nil)
  end
end

local function stopLogin()
  if signingIn then
    program.stop(signingIn)
    signingIn = nil
  end
end

-- It waits for the user in the browser, and other changes may come first.
function M.login()
  stopLogin()

  flow.run(function()
    local event = flow.event()
    local said = {}
    local running = program.start(event, operator.login(programs.preferences()), ANYTHING, function(line)
      local url = string.match(line, "https://%S+")
      table.insert(said, line)

      if url then
        noctalia.runAsync({ "xdg-open", url })
      end
    end)

    if running == nil then
      return
    end

    signingIn = running

    while running.isOpen do
      flow.wait(event)
    end

    -- Another one took its place, or the user went back.
    if signingIn ~= running then
      return
    end

    signingIn = nil

    if running.exitCode ~= 0 then
      M.refuse("login", failure(running.exitCode or -1, table.concat(said, "\n")), M.login)
      session.publish()
    end

    reader.askChoices()
    reader.ask()
  end)
end

function M.switch(id: string)
  stopLogin()
  M.change("switch", id, { "tailscale", "switch", id })
end

function M.startService()
  ask("start", function()
    return START
  end)
end

return table.freeze(M)
