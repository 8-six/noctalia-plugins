--!strict
-- A serial port for the frames of JieLi's chips. The one over the connection that carries the audio comes first: the
-- characteristics take a second one, during which an owner heard crackling. Only `socat` can open the first.

local flow = require("../shared/flow.luau")
local gatt = require("./gatt.luau")
local link = require("./link.luau")
local program = require("../shared/program.luau")

export type Port = {
  write: (data: string) -> (), -- waits
  isOpen: () -> boolean,
  close: () -> (),
}

type Listener = (data: string) -> ()

local SOCAT = "socat"
local BLUETOOTH, RFCOMM = 31, 3 -- the numbers of Linux
local CONNECTED = "starting data transfer loop"
local BYTES = "^[<>] |^ [0-9a-f]{2}" -- a line with their direction, and one with their hexadecimal text
local CONNECT_MS = 8000
-- Pieces without a pause between them crashed a QCY H3 Pro.
local PIECE_MS = 60

local M = {}

function M.hasRadio(): boolean
  return noctalia.commandExists(SOCAT)
end

-- The address as the kernel wants it, from its last byte to its first, then the channel and a byte to fill.
local function socketOf(address: string, channel: number): string
  local octets = string.split(address, ":")
  local reversed = {}

  for i = #octets, 1, -1 do
    table.insert(reversed, octets[i])
  end

  return string.format(
    "SOCKET-CONNECT:%d:%d:x%s%02x00",
    BLUETOOTH,
    RFCOMM,
    string.lower(table.concat(reversed)),
    channel
  )
end

function M.openRadio(context: link.Context, address: string, channel: number, onData: Listener): Port
  local isConnected, isReceived = false, false

  local command = { SOCAT, "-d", "-d", "-x", socketOf(address, channel), "STDIN!!OPEN:/dev/null" }
  local started = program.start(context.event, command, `{CONNECTED}|{BYTES}`, function(line)
    if string.find(line, CONNECTED, 1, true) then
      isConnected = true
      flow.fire(context.event)
    elseif string.find(line, "^[<>] ") then
      isReceived = string.sub(line, 1, 1) == ">"
    elseif isReceived and string.find(line, "^ %x%x") then
      local octets = {}

      for octet in string.gmatch(line, "%x%x") do
        table.insert(octets, string.char(tonumber(octet, 16) :: number))
      end

      onData(table.concat(octets))
    end
  end)
  local radio = started or link.fail("closed")

  local isDone, problem = pcall(
    link.till,
    context,
    function()
      return isConnected
    end,
    CONNECT_MS,
    function()
      return radio.isOpen
    end
  )

  if not isDone or not isConnected then
    program.stop(radio)
    error(if isDone then "silent" else problem, 0)
  end

  return {
    write = function(data)
      if not program.write(radio, data) then
        link.fail("closed")
      end
    end,
    isOpen = function()
      return radio.isOpen
    end,
    close = function()
      program.stop(radio)
    end,
  }
end

function M.openGatt(
  context: link.Context,
  audio: string,
  target: gatt.Target,
  writer: number,
  notifier: number,
  onData: Listener
): Port
  local open = gatt.open(context, audio, target)
  local isDone, problem = pcall(gatt.notify, open, notifier, onData)

  if not isDone then
    gatt.close(open)
    error(problem, 0)
  end

  return {
    write = function(data)
      local size = gatt.sizeOf(open, writer)

      for at = 1, #data, size do
        if at > 1 then
          flow.sleep(PIECE_MS)
        end

        gatt.write(open, writer, string.sub(data, at, at + size - 1))
      end
    end,
    isOpen = function()
      return gatt.isOpen(open)
    end,
    close = function()
      gatt.close(open)
    end,
  }
end

return table.freeze(M)
