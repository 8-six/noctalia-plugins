--!strict
-- [[service]] Keeps the accounts, writes the files for git and ssh, and asks the agent of 1Password for its keys.

local agent = require("./service/agent.luau")
local book = require("./lib/book.luau")
local client = require("./lib/client.luau")
local clock = require("./shared/clock.luau")
local flow = require("./shared/flow.luau")
local history = require("./service/history.luau")
local keys = require("./lib/keys.luau")
local log = require("./lib/log.luau")
local session = require("./service/session.luau")
local tester = require("./service/tester.luau")
local writer = require("./service/writer.luau")

-- What the panel sent is checked like a file, because both come from outside.
local function change(edit: (raw: any) -> ())
  local raw = table.clone(session.state.book) :: any
  raw.accounts, raw.servers = table.clone(raw.accounts), table.clone(raw.servers)
  raw.choices = table.clone(raw.choices)
  edit(raw)

  session.state.book = book.normalize(raw)
  session.save()
  tester.forget()
  history.read(true)
  session.publish()
  flow.run(writer.apply)
end

local function put(list: { any }, item: any)
  for i, one in list do
    if one.id == item.id then
      list[i] = item
      return
    end
  end

  table.insert(list, item)
end

local function remove(list: { any }, id: any)
  for i, one in list do
    if one.id == id then
      table.remove(list, i)
      return
    end
  end
end

local COMMANDS: { [string]: ((value: any) -> ())? } = {
  save_account = function(value)
    change(function(raw)
      put(raw.accounts, value)
    end)
  end,
  remove_account = function(value)
    change(function(raw)
      remove(raw.accounts, value)
    end)
  end,
  save_server = function(value)
    change(function(raw)
      put(raw.servers, value)
    end)
  end,
  remove_server = function(value)
    change(function(raw)
      remove(raw.servers, value)
    end)
  end,
  choose = function(value)
    change(function(raw)
      raw.choices[value.name] = value.value
    end)
  end,
  test = function(value)
    tester.test(if value then value.kind else nil, if value then value.id else nil)
  end,
  test_host = tester.testHost,
  trust = tester.trust,
  open_app = function()
    noctalia.runAsync({ "1password" })
  end,
  clear_uses = history.clear,
  refresh = function()
    agent.ask()
    flow.run(writer.apply)
  end,
}

local function onCommand(command: client.Command)
  local run = COMMANDS[command.op]

  if run then
    run(command.value)
  end
end

local function onPanel(isOpen: boolean?)
  session.isPanelOpen = isOpen == true
  history.follow()

  if session.isPanelOpen then
    agent.ask()
    flow.run(writer.askGit)
  else
    tester.forget()
    session.publish()
  end
end

function update()
  clock.tick()
end

function onResume()
  agent.ask()
end

function onConfigChanged()
  agent.ask()
  flow.run(writer.apply)
end

-- The files of ours would go on without the plugin, so it takes its lines with it. They come back with it, too.
function onExit(_signal: string, reason: string)
  if reason == "disable" or reason == "uninstall" then
    writer.leave()
  end
end

-- `noctalia msg plugin 8-six/ssh-keys:service all test` or `refresh`.
function onIpc(event: string)
  if event == "test" or event == "refresh" then
    client.send(event, nil)
  else
    log.warn(`unknown event {event}`)
  end
end

session.load()
session.publish()
noctalia.state.watch(keys.COMMAND, onCommand)
noctalia.state.watch(keys.PANEL_OPEN, onPanel)
agent.ask()
flow.run(writer.apply)
history.follow()
flow.run(writer.askGit)
