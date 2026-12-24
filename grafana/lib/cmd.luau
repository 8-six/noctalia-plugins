--!strict
-- Request queue from an entry to the service. Each entry writes only cmd.<source>; the service
-- answers in service.ack.<source> with the result of each sequence number.

local keys = require("./keys.luau")
local log = require("./log.luau")
local types = require("./types.luau")

type ReplyFn = types.ReplyFn

export type Queue = {
  send: (op: string, args: any?, onReply: ReplyFn?) -> (),
}

type Command = { seq: number, op: string, args: any }

local MAX_PENDING = 30

local M = {}

-- Runs the callbacks whose results arrived.
local function deliver(callbacks: { [string]: ReplyFn? }, results: { [string]: any })
  for id, result in results do
    local callback = callbacks[id]

    if callback == nil then
      continue
    end

    callbacks[id] = nil
    local ok, err = pcall(callback, result)

    if not ok then
      log.error(`reply handler failed: {err}`)
    end
  end
end

local function unconfirmed(pending: { Command }, confirmed: number): { Command }
  local waiting: { Command } = {}

  for _, command in pending do
    if command.seq > confirmed then
      table.insert(waiting, command)
    end
  end

  return waiting
end

function M.new(source: string): Queue
  local pending: { Command } = {}
  local callbacks: { [string]: ReplyFn? } = {}
  local lastSeq = 0

  local function publish()
    noctalia.state.set(`{keys.CMD_PREFIX}{source}`, { cmds = pending })
  end

  -- The service confirms a number at once and sends its result later, so the queue shrinks by
  -- number and a callback waits for its own result.
  noctalia.state.watch(`{keys.ACK_PREFIX}{source}`, function(ack)
    if type(ack) ~= "table" then
      return
    end

    local waiting = unconfirmed(pending, tonumber(ack.seq) or 0)

    if #waiting ~= #pending then
      pending = waiting
      publish()
    end

    if type(ack.results) == "table" then
      deliver(callbacks, ack.results)
    end
  end)

  return {
    send = function(op, args, onReply)
      lastSeq = math.max(noctalia.nowMs(), lastSeq + 1)
      table.insert(pending, { seq = lastSeq, op = op, args = args or {} })

      if #pending > MAX_PENDING then
        table.remove(pending, 1)
      end

      if onReply then
        callbacks[tostring(lastSeq)] = onReply
      end

      publish()
    end,
  }
end

return table.freeze(M)
