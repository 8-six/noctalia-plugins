--!strict
-- Logs in with the key of an account, on one host after the other: 1Password asks for each. Its window may close the
-- panel, so the results stay, and a notification says them.

local address = require("../lib/address.luau")
local answer = require("../lib/answer.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local commands = require("../shared/command.luau")
local flow = require("../shared/flow.luau")
local session = require("./session.luau")
local storage = require("../shared/storage.luau")
local written = require("../lib/written.luau")

local FILE = "tests.json"
local TEST_MS = 60000 -- time to answer 1Password
local CONNECT = { "-o", "BatchMode=yes", "-o", "ConnectTimeout=10" }
local KINDS = { "ok", "denied", "host", "offline", "agent", "failed" }

local M = {}

local function now(): number
  return noctalia.nowMs() // 1000
end

local function testsOf(one: book.Account): { client.Test }
  local tests: { client.Test } = {}
  local isListed: { [string]: boolean? } = {}

  for _, place in one.places do
    local alias = written.alias(one, place)

    if not isListed[alias] then
      isListed[alias] = true
      local test: client.Test = {
        key = alias,
        id = one.id,
        host = address.text({ host = place.host, path = "", user = "", port = place.port }),
        target = `{place.user}@{alias}`,
        state = "waiting",
        at = now(),
      }
      table.insert(tests, test)
    end
  end

  return tests
end

-- Keeps the ones of the other accounts.
local function put(id: string, tests: { client.Test })
  local kept: { client.Test } = {}

  for _, test in session.state.tests do
    if test.id ~= id then
      table.insert(kept, test)
    end
  end

  table.move(tests, 1, #tests, #kept + 1, kept)
  session.state.tests = kept
end

-- What was true before is shown until the next test. What no account has any more is not.
function M.load()
  local saved = storage.read(FILE)
  local found: { client.Test } = {}

  for _, one in session.state.book.accounts do
    for _, test in testsOf(one) do
      for _, old in if type(saved) == "table" then saved else {} do
        if type(old) == "table" and old.key == test.key and table.find(KINDS, old.state) then
          test.state, test.at = old.state, tonumber(old.at) or 0
          test.login = if type(old.login) == "string" then old.login else nil
          table.insert(found, test)
        end
      end
    end
  end

  session.state.tests = found
end

local function command(test: client.Test): { string }
  local words = { "env", "NOCTALIA_SSH_TEST=1", "ssh" }
  local paths = session.paths()
  table.move(CONNECT, 1, #CONNECT, #words + 1, words)

  -- While the lines are out of the user's files, ours is asked by its name.
  if paths and not session.state.book.choices.isOn then
    table.move({ "-F", `{paths.folder}/{written.SSH}` }, 1, 2, #words + 1, words)
  end

  table.move({ "-T", test.target }, 1, 2, #words + 1, words)

  return words
end

local function try(test: client.Test)
  test.state = "running"
  session.publish()

  local result = session.run(command(test), TEST_MS)
  local found = if result.timedOut
    then { kind = "agent" } :: answer.Answer
    else answer.of(`{result.stdout}\n{result.stderr}`, result.exitCode)
  test.state, test.login, test.at = found.kind, found.login, now()
  session.publish()
end

local function tell(one: book.Account, tests: { client.Test })
  local lines: { string } = {}
  local isFine = true

  for _, test in tests do
    local isGood = test.state == "ok" and client.twin(session.state, test) == nil
    local said = noctalia.tr(if test.state == "ok" and not isGood then "test.twin" else `test.{test.state}`)
    isFine = isFine and isGood
    table.insert(lines, `{test.host}: {if isGood and test.login then test.login else said}`)
  end

  local notify = if isFine then noctalia.notify else noctalia.notifyError
  notify(noctalia.tr(if isFine then "test.good" else "test.bad", { name = one.name }), table.concat(lines, "\n"))
end

-- `onDone` runs once the site has said who the account is.
function M.test(id: string, onDone: () -> ())
  local one: book.Account? = book.find(session.state.book.accounts, id)

  if one == nil or client.isTesting(session.state.tests) then
    return
  end

  local tests = testsOf(one)
  put(id, tests)
  session.publish()

  flow.run(function()
    for _, test in tests do
      try(test)
    end

    storage.write(FILE, session.state.tests)

    if not session.isPanelOpen then
      tell(one, tests)
    end

    onDone()
  end)
end

-- ssh shows the fingerprint of the host, and the user says yes to it.
function M.trust(key: string)
  for _, test in session.state.tests do
    if test.key == key then
      noctalia.runInTerminal(commands.words({ "ssh", "-T", test.target }))
    end
  end
end

-- After a change of an account, or its end: another key makes all of them old, and a host that is gone its own.
function M.sift(id: string, isSameKey: boolean)
  if client.isTesting(session.state.tests) then
    return
  end

  local one: book.Account? = book.find(session.state.book.accounts, id)
  local kept: { client.Test } = {}

  for _, test in if one and isSameKey then testsOf(one) else {} do
    for _, old in session.state.tests do
      if old.key == test.key then
        table.insert(kept, old)
      end
    end
  end

  put(id, kept)
  storage.write(FILE, session.state.tests)
end

return table.freeze(M)
