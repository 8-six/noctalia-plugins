--!strict
-- mitmproxy, with the plugin's addon in it: starts it, tells it which profile has which port, and reads what it says.

local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local flow = require("../shared/flow.luau")
local flows = require("../lib/flows.luau")
local password = require("../lib/password.luau")
local plan = require("../lib/plan.luau")
local programs = require("../shared/program.luau")

export type Listener = { profile: string, port: number, upstream: string?, login: string? }
export type Hearer = {
  onFlows: ({ flows.Flow }) -> (),
  onHits: ({ [string]: number }) -> (),
  onEnd: (line: string) -> (),
}

local READY_MS, ANSWER_MS = 40000, 10000 -- the first start of a container takes its time
local MARK = "^@devtools (.+)$"
local SETTINGS = `{files.AUTHORITY}/config.yaml`

local program: programs.Program? = nil
local event = flow.event()
local answers: { [number]: { problem: string?, value: any }? } = {}
local key: string? = nil
local lastId = 0
local lastLine = ""
local isStopping = false

local M = {}

local function random(): string
  local result = commands.run({ "od", "-An", "-vtu1", `-N{password.BYTES}`, "/dev/urandom" })
  local bytes: { number } = {}

  for number in string.gmatch(result.stdout, "%d+") do
    table.insert(bytes, tonumber(number) :: number)
  end

  if #bytes < password.BYTES then
    commands.fail("capture", "/dev/urandom")
  end

  return password.of(bytes)
end

local function secret(): string?
  local path = files.path(SETTINGS)
  local content = if path and noctalia.fileExists(path) then noctalia.readFile(path) else nil

  return if content then string.match(content, 'web_password: "([%w%-]+)"') else nil
end

-- The page of mitmproxy wants a password. It stays in a file, or every user would see it among the arguments.
local function prepare()
  local folder, path = files.path(files.AUTHORITY), files.path(SETTINGS)

  if folder == nil or path == nil then
    commands.fail("capture", "no data folder")
  end

  local own = folder :: string
  noctalia.mkdirAll(own)
  commands.run({ "chmod", "700", own })

  if secret() == nil then
    noctalia.writeFile(path :: string, `web_password: "{random()}"\n`)
  end
end

local function onMessage(message: any, hearer: Hearer)
  if type(message) ~= "table" then
    return
  elseif type(message.flows) == "table" then
    hearer.onFlows(message.flows)
  elseif type(message.hits) == "table" then
    hearer.onHits(message.hits)
  elseif message.ready then
    key = tostring(message.ready)
    flow.fire(event)
  elseif type(message.answer) == "table" and tonumber(message.answer.id) then
    answers[message.answer.id] = message.answer
    flow.fire(event)
  end
end

local function follow(own: programs.Program, hearer: Hearer)
  while own.isOpen do
    flow.wait(event)
  end

  if program == own then
    program, key = nil, nil
    hearer.onEnd(if isStopping then "" else lastLine)
  end
end

-- Waits until it listens. `capture.plugin` has the addon.
function M.start(runner: plan.Runner, capture: plan.Capture, hearer: Hearer)
  prepare()

  if runner.engine then
    -- One that outlived a crash of the shell would keep the ports.
    commands.run({ runner.engine.name, "rm", "--force", plan.CONTAINER })
  end

  key, lastLine, isStopping, answers = nil, "", false, {}

  local started = programs.start(event, plan.capture(runner, capture), ".", function(line)
    local content = string.match(line, MARK)

    if content then
      onMessage(noctalia.json.decode(content), hearer)
    else
      lastLine = line
    end
  end)

  if started == nil then
    commands.fail("capture", lastLine)
  end

  local own = started :: programs.Program
  program = own

  flow.till(event, function()
    return key ~= nil or not own.isOpen
  end, READY_MS)

  if key == nil then
    program = nil
    programs.stop(own)
    commands.fail(if string.find(lastLine, "Errno 98", 1, true) then "ports" else "capture", lastLine)
  end

  flow.run(function()
    follow(own, hearer)
  end)
end

function M.isOn(): boolean
  return program ~= nil and key ~= nil
end

function M.stop()
  if program then
    isStopping = true
    programs.stop(program)
  end
end

-- What Chromium trusts while it is captured.
function M.key(): string?
  return key
end

-- Waits for the answer of the addon, `ms` at most.
function M.ask(op: string, value: any, ms: number?): any
  if program == nil then
    commands.fail("capture", "")
  end

  local own = program :: programs.Program

  lastId += 1
  local id = lastId
  local command = noctalia.json.encode({ id = id, op = op, value = value })
  programs.write(own, `{command}\n`)

  flow.till(event, function()
    return answers[id] ~= nil or not own.isOpen
  end, ms or ANSWER_MS)

  local answer = answers[id]
  answers[id] = nil

  if answer == nil or answer.problem then
    commands.fail(if op == "listen" then "ports" else "capture", if answer then answer.problem else lastLine)
  end

  return (answer :: any).value
end

-- With what logs in, for the user's own browser.
function M.page(port: number): string
  return `http://127.0.0.1:{port}/?token={secret()}`
end

return table.freeze(M)
