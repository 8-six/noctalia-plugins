--!strict
-- Request queue from an entry to the service. Each entry writes only cmd.<source>; the service
-- answers in service.ack.<source> with the result of each sequence number.

local keys = require("./keys.luau")
local log = require("./log.luau")
local types = require("./types.luau")

type ReplyFn = types.ReplyFn

export type Queue = {
  send: (op: string, args: any?, onReply: ReplyFn?) -> (),
  expire: (nowMs: number) -> (), -- answers for a service that stopped, once a second is enough
}

type Waiting = { reply: ReplyFn, untilMs: number }

type Command = { seq: number, op: string, args: any }

local MAX_PENDING = 30
local PATIENCE_MS = 45000 -- longer than the slowest request of the service

local M = {}

local function answer(callbacks: { [string]: Waiting? }, id: string, result: any)
  local waiting = callbacks[id]

  if waiting == nil then
    return
  end

  callbacks[id] = nil
  local ok, err = pcall(waiting.reply, result)

  if not ok then
    log.error(`reply handler failed: {err}`)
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
  local callbacks: { [string]: Waiting? } = {}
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
      for id, result in ack.results do
        answer(callbacks, id, result)
      end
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
        callbacks[tostring(lastSeq)] = { reply = onReply, untilMs = noctalia.nowMs() + PATIENCE_MS }
      end

      publish()
    end,
    expire = function(nowMs)
      for id, waiting in table.clone(callbacks) do
        if waiting and nowMs > waiting.untilMs then
          answer(callbacks, id, { ok = false, error = "timeout" })
        end
      end
    end,
  }
end

return table.freeze(M)
