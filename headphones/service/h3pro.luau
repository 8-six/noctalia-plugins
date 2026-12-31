--!strict
-- A session with a QCY H3 Pro: one command at a time, each with its answer. The headphones send commands too, when one
-- of their buttons changes something.

local flow = require("../shared/flow.luau")
local frame = require("../lib/frame.luau")
local h3pro = require("../lib/h3pro.luau")
local headset = require("../lib/headset.luau")
local link = require("./link.luau")
local log = require("../lib/log.luau")
local port = require("./port.luau")
local record = require("../lib/record.luau")
local session = require("./session.luau")

type Reply = { opcode: number, serial: number, data: string? }

type H3Pro = {
  context: link.Context,
  port: port.Port,
  state: headset.State,
  buffer: string,
  serial: number,
  awaited: Reply?,
  answers: { string }, -- the ones that the headphones wait for
  isStale: boolean,
}

local TARGET = { service = 0xA002, company = 0x521C, name = h3pro.NAME }
local WRITER, NOTIFIER, CHANNEL = 0x0001, 0x0002, 1
local GREET, SET, GET, READ_AGAIN, CUSTOM = 0x03, 0xC0, 0xC1, 0xC4, 0xFF
local EVERYTHING = "\255\255\255\255"
local TRIES, REPLY_MS = 3, 2000
local RESTART_MS = 3000 -- in which they leave after a setting that restarts them

local M = { NAME = h3pro.NAME, FEATURES = h3pro.FEATURES }

local function handle(self: H3Pro, message: frame.Frame)
  local payload = message.payload

  if not frame.isCommand(message) then
    local awaited = self.awaited

    -- A status, the number of the command and the data.
    if awaited and awaited.opcode == message.opcode and string.byte(payload, 2) == awaited.serial then
      awaited.data = string.sub(payload, 3)
    end
  else
    if message.opcode == CUSTOM then
      h3pro.take(self.state, string.sub(payload, 2))
      self.context.onState()
    elseif message.opcode == READ_AGAIN then
      self.isStale = true
    end

    if frame.wantsReply(message) and payload ~= "" then
      table.insert(self.answers, frame.encode(0, message.opcode, "\0" .. string.sub(payload, 1, 1)))
    end
  end

  flow.fire(self.context.event)
end

local function answer(self: H3Pro)
  while #self.answers > 0 do
    self.port.write(table.remove(self.answers, 1) :: string)
  end
end

local function askOnce(self: H3Pro, opcode: number, parameters: string): string
  self.serial = (self.serial + 1) % 256

  local reply: Reply = { opcode = opcode, serial = self.serial }
  self.awaited = reply
  self.port.write(frame.encode(frame.COMMAND + frame.WANTS_REPLY, opcode, string.char(self.serial) .. parameters))

  local deadline = noctalia.nowMs() + REPLY_MS

  repeat
    answer(self)

    local isInTime = link.till(self.context, function()
      return reply.data ~= nil or #self.answers > 0
    end, deadline - noctalia.nowMs(), self.port.isOpen)
  until reply.data or not isInTime

  self.awaited = nil

  return reply.data or link.fail("silent")
end

local function ask(self: H3Pro, opcode: number, parameters: string): string
  for _ = 2, TRIES do
    local isDone, result = pcall(askOnce, self, opcode, parameters)

    if isDone then
      return result
    elseif link.reasonOf(result) ~= "silent" then
      error(result, 0)
    end
  end

  return askOnce(self, opcode, parameters)
end

local function readNative(self: H3Pro)
  self.isStale = false
  h3pro.takeNative(self.state, ask(self, GET, EVERYTHING))
  self.context.onState()
end

local function readRecord(self: H3Pro, id: number)
  h3pro.take(self.state, ask(self, CUSTOM, record.encode(record.REQUEST, string.char(id))))
  self.context.onState()
end

-- Only one that is not there is silent, and its setting stays out.
local function load(self: H3Pro)
  readNative(self)

  for _, id in h3pro.RECORDS do
    local isDone, problem = pcall(readRecord, self, id)

    if not isDone and link.reasonOf(problem) ~= "silent" then
      error(problem, 0)
    elseif not isDone then
      log.info(`the headphones do not have the record {id}`)
    end
  end
end

-- They may leave before they answer. The next session reads what they took.
local function writeRestarting(self: H3Pro, setting: record.Record)
  local isDone, problem = pcall(function()
    askOnce(self, CUSTOM, record.encode(setting.id, setting.value))
  end)

  if not isDone and link.reasonOf(problem) ~= "silent" then
    error(problem, 0)
  end

  link.pause(self.context, RESTART_MS, self.port.isOpen)
  load(self)
end

local function apply(self: H3Pro, key: string, value: any)
  if h3pro.isNative(key) then
    ask(self, SET, h3pro.encodeNative(key, value) or link.fail("refused"))
    readNative(self)
  else
    local setting = h3pro.encode(key, value) or link.fail("refused")

    if table.find(h3pro.restarts(self.state), key) then
      writeRestarting(self, setting)
    else
      ask(self, CUSTOM, record.encode(setting.id, setting.value))
      readRecord(self, setting.id)
    end
  end

  -- They accept values that they then ignore.
  if not headset.has(self.state, key, value) then
    link.fail("refused")
  end
end

-- Before the greeting the headphones answer nothing else.
local function start(context: link.Context, open: (onData: (string) -> ()) -> port.Port): H3Pro
  local state: headset.State = { battery = {}, keys = {} }
  local self: H3Pro = {
    context = context,
    port = nil :: any, -- it opens below, and hands over bytes as soon as it does
    state = state,
    buffer = "",
    serial = 0,
    awaited = nil,
    answers = {},
    isStale = false,
  }

  self.port = open(function(data)
    local frames: { frame.Frame }
    frames, self.buffer = frame.decode(self.buffer .. data)

    for _, message in frames do
      handle(self, message)
    end
  end)

  local isDone, problem = pcall(function()
    self.state.firmware = h3pro.greeted(ask(self, GREET, EVERYTHING .. "\0")) or link.fail("wrong_model")
    load(self)
  end)

  if not isDone then
    self.port.close()
    error(problem, 0)
  end

  return self
end

local function connect(context: link.Context, audio: string, address: string): H3Pro
  if port.hasRadio() then
    local isDone, result = pcall(start, context, function(onData)
      return port.openRadio(context, address, CHANNEL, onData)
    end)

    if isDone then
      return result
    elseif link.reasonOf(result) == "wrong_model" or not context.isWanted() then
      error(result, 0)
    end

    log.info(`no serial port, trying the characteristics: {result}`)
  end

  return start(context, function(onData)
    return port.openGatt(context, audio, TARGET, WRITER, NOTIFIER, onData)
  end)
end

function M.open(context: link.Context, audio: string, address: string): session.Session
  local self = connect(context, audio, address)

  return {
    state = self.state,
    isOpen = self.port.isOpen,
    close = self.port.close,
    restarts = function()
      return h3pro.restarts(self.state)
    end,
    isDue = function()
      return self.isStale or #self.answers > 0
    end,
    attend = function()
      answer(self)

      if self.isStale then
        readNative(self)
      end
    end,
    refresh = function()
      readNative(self)

      local timer = self.state.timer

      if timer and timer.minutes > 0 then
        readRecord(self, record.TIMER)
      end
    end,
    apply = function(key, value)
      apply(self, key, value)
    end,
  }
end

return table.freeze(M)
