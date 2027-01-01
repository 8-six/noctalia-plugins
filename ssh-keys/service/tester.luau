--!strict
-- Logs in with the keys, one after the other: 1Password asks for each.

local address = require("../lib/address.luau")
local answer = require("../lib/answer.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local session = require("./session.luau")
local written = require("../lib/written.luau")

local TEST_MS = 60000 -- time to answer 1Password
local CONNECT = { "-o", "BatchMode=yes", "-o", "ConnectTimeout=10" }

local isRunning = false

local M = {}

local function ofAccount(one: book.Account): { client.Test }
  local tests: { client.Test } = {}
  local isListed: { [string]: boolean? } = {}

  for _, place in one.places do
    local alias = written.alias(one, place)

    if not isListed[alias] then
      isListed[alias] = true
      local test: client.Test = {
        key = alias,
        kind = "account",
        id = one.id,
        host = address.text({ host = place.host, path = "", user = "", port = place.port }),
        target = `{place.user}@{alias}`,
        state = "waiting",
      }
      table.insert(tests, test)
    end
  end

  return tests
end

local function ofHost(one: book.Server, host: string): client.Test
  return { key = `server:{host}`, kind = "server", id = one.id, host = host, target = host, state = "waiting" }
end

-- A pattern is of many, so only names can be tried.
local function ofServer(one: book.Server): { client.Test }
  local tests: { client.Test } = {}

  for _, host in one.hosts do
    if not string.find(host, "[%*%?!]") then
      table.insert(tests, ofHost(one, host))
    end
  end

  return tests
end

local function wanted(kind: string?, id: string?): { client.Test }
  local shown, tests = session.state.book, {} :: { client.Test }

  local function add(more: { client.Test })
    table.move(more, 1, #more, #tests + 1, tests)
  end

  for _, one in if kind == "server" then {} else shown.accounts do
    if id == nil or one.id == id then
      add(ofAccount(one))
    end
  end

  for _, one in if kind == "account" then {} else shown.servers do
    if id == nil or one.id == id then
      add(ofServer(one))
    end
  end

  return tests
end

local function command(test: client.Test): { string }
  local words = { "env", "NOCTALIA_SSH_TEST=1", "ssh" }
  local paths = session.paths()
  table.move(CONNECT, 1, #CONNECT, #words + 1, words)

  -- While the lines are out of the user's files, ours is asked by its name.
  if paths and not session.state.book.choices.isOn then
    table.move({ "-F", `{paths.folder}/{written.SSH}` }, 1, 2, #words + 1, words)
  end

  table.move(if test.kind == "account" then { "-T", test.target } else { test.target, "true" }, 1, 2, #words + 1, words)

  return words
end

local function try(test: client.Test)
  test.state = "running"
  session.publish()

  local result = session.run(command(test), TEST_MS)
  local found = if result.timedOut
    then { kind = "agent" } :: answer.Answer
    else answer.of(`{result.stdout}\n{result.stderr}`, result.exitCode)
  test.state, test.login = found.kind, found.login
  session.publish()
end

local function run(tests: { client.Test })
  if isRunning or #tests == 0 then
    return
  end

  isRunning = true
  session.state.tests = tests
  session.publish()

  flow.run(function()
    for _, test in tests do
      try(test)
    end

    isRunning = false
  end)
end

function M.test(kind: string?, id: string?)
  run(wanted(kind, id))
end

function M.testHost(host: string)
  local found = address.parse(host)
  local one = if found then book.serverFor(session.state.book, found.host) else nil

  if found and one then
    run({ ofHost(one, found.host) })
  end
end

-- ssh shows the fingerprint of the host, and the user says yes to it.
function M.trust(key: string)
  for _, test in session.state.tests do
    if test.key == key then
      noctalia.runInTerminal(commands.words({ "ssh", "-T", test.target }))
    end
  end
end

-- What a change made old.
function M.forget()
  if not isRunning then
    session.state.tests = {}
  end
end

return table.freeze(M)
