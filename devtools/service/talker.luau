--!strict
-- Keeps one talk with a server open, over WebSocket or as server-sent events.

local browsers = require("../lib/browsers.luau")
local clock = require("../shared/clock.luau")
local commands = require("./commands.luau")
local files = require("../lib/files.luau")
local flow = require("../shared/flow.luau")
local live = require("../lib/live.luau")
local plan = require("../lib/plan.luau")
local programs = require("../shared/program.luau")
local requests = require("../lib/requests.luau")
local storage = require("../shared/storage.luau")

local SETTINGS = `{files.PRIVATE}/talk.json`
local SAYING = `{files.PRIVATE}/say-`
local WRITE_MS = 300 -- between two writes of the messages
local CLOSING_MS = 1500 -- for the other side to say goodbye

local event = flow.event()
local program: programs.Program? = nil
local entries: { live.Entry } = {}
local isDue = false
local said = 0

local M = {}

-- `cookies` is the value of a Cookie header, or "".
local function settingsOf(kind: live.Kind, request: requests.Request, cookies: string, trusted: string): any
  local headers: { { string } } = {}
  local proxy = browsers.proxy(request.proxy)

  for i, header in requests.headers(request.headers) do
    headers[i] = { header.name, header.value }
  end

  if cookies ~= "" then
    table.insert(headers, { "Cookie", cookies })
  end

  return {
    kind = kind,
    url = live.address(kind, request.url),
    headers = headers,
    proxy = proxy,
    trust = if trusted ~= "" then trusted else nil,
  }
end

local function writeSoon(state: live.State, onNews: () -> ())
  if isDue then
    return
  end

  isDue = true
  clock.after(WRITE_MS, function()
    isDue = false
    storage.write(files.MESSAGES, live.previews(entries))
    state.t = noctalia.nowMs()
    onNews()
  end)
end

function M.clear(state: live.State, onNews: () -> ())
  table.clear(entries)
  state.received, state.sent, state.shown = 0, 0, nil
  writeSoon(state, onNews)
end

-- Runs until the talk ends. What it hears goes into `state` and files.MESSAGES, and `onNews` runs after each change.
function M.talk(
  runner: plan.Runner,
  state: live.State,
  request: requests.Request,
  cookies: string,
  trusted: string,
  onNews: () -> ()
)
  local private, folder = files.path(files.PRIVATE) or "", `{noctalia.pluginDir()}/bridge`
  local folders = { folder, private }

  if trusted ~= "" then
    table.insert(folders, trusted)
  end

  M.clear(state, onNews)
  storage.write(SETTINGS, settingsOf(state.kind, request, cookies, trusted))
  state.state = "connecting"
  onNews()

  local arguments = { "-I", "-B", `{folder}/talk.py`, files.path(SETTINGS) or "" }
  local last = ""
  local own = programs.start(event, plan.run(runner, "python3", folders, arguments), ".", function(line)
    local message = noctalia.json.decode(line)

    if type(message) ~= "table" then
      last = line
    elseif live.take(state, entries, message) then
      writeSoon(state, onNews)
    else
      onNews()
    end
  end)
  program = own

  while own and own.isOpen do
    flow.wait(event)
  end

  if program == own then
    program = nil
  end

  noctalia.removeFile(files.path(SETTINGS) or "")
  state.state = "off"

  if state.problem == nil and state.closed == nil and (own == nil or own.exitCode ~= 0) then
    state.problem = last
  end

  onNews()
end

-- Sends what files.SAYING_NOW has.
function M.say()
  local own = program
  local message = storage.read(files.SAYING_NOW)

  if own == nil or type(message) ~= "table" or type(message.text) ~= "string" then
    return
  end

  said += 1
  local path = files.path(SAYING .. tostring(said)) or ""
  noctalia.writeFile(path, message.text)

  if not programs.write(own, `send {path}\n`) then
    noctalia.removeFile(path)
    commands.fail("talk")
  end
end

-- Leaves the whole of one message in files.MESSAGE.
function M.show(state: live.State, number: number?)
  state.shown = nil

  for _, entry in entries do
    if entry.number == number then
      storage.write(files.MESSAGE, entry)
      state.shown = number
    end
  end
end

function M.close()
  local own = program

  if own == nil then
    return
  end

  programs.write(own, "close\n")
  flow.till(event, function()
    return not own.isOpen
  end, CLOSING_MS)
  programs.stop(own)
end

-- At the end of the shell, which waits for nothing.
function M.stop()
  if program then
    programs.stop(program)
  end
end

return table.freeze(M)
