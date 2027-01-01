--!strict
-- Asks the agent of 1Password for its public keys. It lets nobody know when they change, so it is asked again.

local answer = require("../lib/answer.luau")
local bookLib = require("../lib/book.luau")
local client = require("../lib/client.luau")
local clock = require("../shared/clock.luau")
local flow = require("../shared/flow.luau")
local session = require("./session.luau")
local writer = require("./writer.luau")

local ASK_MS = 8000
local OPEN_MS, WAITING_MS, CLOSED_MS = 15000, 4000, 60000
local EMPTY = 1 -- what ssh-add ends with when the agent has no keys

local timer: clock.Timer? = nil
local isAsking = false

local M = {}

local function isUsed(book: bookLib.Book, blob: string): boolean
  for _, one in book.accounts do
    if one.key == blob or one.signs == blob then
      return true
    end
  end

  for _, one in book.servers do
    if one.key == blob then
      return true
    end
  end

  return false
end

-- The ones of now, and the ones that an account still needs.
local function merged(book: bookLib.Book, found: { bookLib.Key }): { bookLib.Key }
  local keys = table.clone(found)
  local isFound: { [string]: boolean? } = {}

  for _, key in found do
    isFound[key.blob] = true
  end

  for _, key in book.keys do
    if not isFound[key.blob] and isUsed(book, key.blob) then
      table.insert(keys, key)
    end
  end

  return keys
end

local function isSame(a: { bookLib.Key }, b: { bookLib.Key }): boolean
  if #a ~= #b then
    return false
  end

  for i, key in a do
    if key.blob ~= b[i].blob or key.name ~= b[i].name then
      return false
    end
  end

  return true
end

local function keep(found: { bookLib.Key })
  local state = session.state
  local keys = merged(state.book, found)
  state.visible = {}

  for i, key in found do
    state.visible[i] = key.blob
  end

  if not isSame(keys, state.book.keys) then
    state.book.keys = keys
    session.save()
    writer.apply()
  end
end

local function ask(): client.Agent
  local paths = session.paths()

  if not noctalia.commandExists("ssh-add") then
    return "missing"
  elseif paths == nil or not noctalia.fileExists(paths.socket) then
    return "off"
  end

  local result = session.run({ "env", `SSH_AUTH_SOCK={paths.socket}`, "ssh-add", "-L" }, ASK_MS)

  if result.exitCode == EMPTY then
    return "empty"
  elseif result.exitCode ~= 0 or result.timedOut then
    return "off"
  end

  keep(answer.keys(result.stdout))

  return "on"
end

local function pause(): number
  if not session.isPanelOpen then
    return CLOSED_MS
  end

  return if session.state.agent == "on" then OPEN_MS else WAITING_MS
end

function M.ask()
  if isAsking then
    return
  end

  isAsking = true

  if timer then
    clock.cancel(timer)
  end

  flow.run(function()
    local before = session.state.agent
    local count = #session.state.visible
    session.state.agent = ask()
    isAsking = false

    if session.state.agent ~= before or #session.state.visible ~= count or session.isPanelOpen then
      session.publish()
    end

    timer = clock.after(pause(), M.ask)
  end)
end

return M
