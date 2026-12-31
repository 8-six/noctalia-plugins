--!strict
-- Requests from the other entries: noctalia.state "cmd.<source>" in, "service.ack.<source>" out.

local apps = require("./app.luau")
local browse = require("./browse.luau")
local cards = require("./cards.luau")
local connections = require("./connections.luau")
local fetcher = require("./fetcher.luau")
local importer = require("./importer.luau")
local keys = require("../lib/keys.luau")
local log = require("../lib/log.luau")
local syncer = require("./syncer.luau")
local types = require("../lib/types.luau")

type App = apps.App
type Handler = (app: App, args: any, reply: types.ReplyFn) -> ()
type Entry = { run: Handler, isWrite: boolean }
type Outbox = { seq: number, results: { [string]: any }, order: { string } }

local KEPT_RESULTS = 20
local MAX_COLUMNS = 4

local M = {}

local function reads(run: Handler): Entry
  return { run = run, isWrite = false }
end

local function writes(run: Handler): Entry
  return { run = run, isWrite = true }
end

local HANDLERS: { [string]: Entry? } = {
  ["conn.save"] = writes(connections.save),
  ["conn.delete"] = writes(connections.delete),
  ["conn.test"] = reads(connections.test),
  ["card.import"] = writes(importer.fromLink),
  ["card.create"] = writes(importer.create),
  ["card.update"] = writes(cards.update),
  ["card.delete"] = writes(cards.delete),
  ["card.restore"] = writes(cards.restore),
  ["card.duplicate"] = writes(cards.duplicate),
  ["card.undo"] = writes(cards.undoSync),
  ["card.apply"] = writes(cards.applySync),
  ["card.dismiss"] = writes(cards.dismissSync),
  ["card.syncNow"] = writes(cards.syncNow),
  ["card.pin"] = writes(cards.pin),
  ["card.preview"] = reads(cards.preview),
  ["card.refresh"] = reads(function(app, args, reply)
    fetcher.refresh(app, args.id)
    reply({ ok = true })
  end),
  ["layout.move"] = writes(cards.move),
  ["layout.resize"] = writes(cards.resize),
  ["layout.arrange"] = writes(cards.arrange),
  -- A new number of columns starts over: the widths dragged for the old one would hide it.
  ["layout.columns"] = writes(function(app, args, reply)
    local count = math.clamp(tonumber(args.columns) or 2, 1, MAX_COLUMNS)

    for _, card in app.config.cards do
      local size = card.size

      if size and args.isWide then
        size.wide = nil
      elseif size then
        size.compact = nil
      end

      if size and size.compact == nil and size.wide == nil then
        card.size = nil
      end
    end

    if args.isWide then
      app.config.layout.wideColumns = count
    else
      app.config.layout.columns = count
    end

    reply({ ok = apps.save(app) })
  end),
  ["browse.dashboards"] = reads(browse.dashboards),
  ["browse.panels"] = reads(browse.panels),
  ["browse.datasources"] = reads(browse.datasources),
  ["sync.all"] = writes(function(app, _args, reply)
    syncer.all(app, true)
    reply({ ok = true })
  end),
}

local function run(app: App, command: any, reply: types.ReplyFn)
  local entry = HANDLERS[command.op]

  if entry == nil then
    reply({ ok = false, error = "unknown_op" })
    return
  end

  if entry.isWrite and app.isReadOnly then
    reply({ ok = false, error = "read_only" })
    return
  end

  local ok, err = pcall(entry.run, app, command.args or {}, reply)

  if not ok then
    log.error(`{command.op} failed: {err}`)
    reply({ ok = false, error = "internal", message = tostring(err) })
  end
end

-- Listens to one source. Numbers already seen are skipped, because the queue is sent again whole.
function M.listen(app: App, source: string)
  local outbox: Outbox = { seq = 0, results = {}, order = {} }

  local function publish()
    noctalia.state.set(`{keys.ACK_PREFIX}{source}`, { seq = outbox.seq, results = outbox.results })
  end

  local function replyTo(seq: number): types.ReplyFn
    return function(result)
      local id = tostring(seq)
      outbox.results[id] = result
      table.insert(outbox.order, id)

      if #outbox.order > KEPT_RESULTS then
        outbox.results[table.remove(outbox.order, 1) or ""] = nil
      end

      publish()
    end
  end

  noctalia.state.watch(`{keys.CMD_PREFIX}{source}`, function(value)
    if type(value) ~= "table" or type(value.cmds) ~= "table" then
      return
    end

    for _, command in value.cmds do
      if command.seq > outbox.seq then
        outbox.seq = command.seq
        run(app, command, replyTo(command.seq))
      end
    end

    publish()
  end)
end

return table.freeze(M)
