--!strict
-- What the parts of the service know together. Each may change it, and `publish` shows it to the other entries.

local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local flow = require("../shared/flow.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local storage = require("../shared/storage.luau")
local written = require("../lib/written.luau")

local FILE = "book.json"
local SOCKET = "~/.1password/agent.sock"
local QUICK_MS, NOT_FOUND = 15000, 127

local M = {
  state = {
    git = "ok",
    book = book.empty(),
    agent = "starting",
    visible = {},
    uses = {},
    tests = {},
    profiles = {},
    problem = nil,
    links = {},
    author = "",
    mail = "",
  } :: client.State,
  isPanelOpen = false,
}

function M.publish()
  noctalia.state.set(keys.STATE, M.state)
end

function M.load()
  M.state.book = book.normalize(storage.read(FILE))
end

function M.save()
  local isSaved, err = storage.write(FILE, M.state.book)

  if not isSaved then
    log.error(`the accounts could not be saved: {err}`)
    M.state.problem = { file = FILE, line = err or "" }
  end
end

-- nil without a folder for the data.
function M.paths(): written.Paths?
  local folder, err = noctalia.pluginDataDir()
  local socket = noctalia.getConfig("agent_socket")

  if folder == nil then
    log.error(`no folder for the data: {err}`)
    return nil
  end

  return { folder = folder, socket = noctalia.expandPath(if socket and socket ~= "" then socket else SOCKET) }
end

-- Waits for a program.
function M.run(command: { string }, ms: number?): CommandResult
  return flow.await(function(onDone)
    if not noctalia.runAsync(command, onDone, ms or QUICK_MS) then
      onDone({ exitCode = NOT_FOUND, stdout = "", stderr = `{command[1]} did not start`, timedOut = false })
    end
  end)
end

return M
