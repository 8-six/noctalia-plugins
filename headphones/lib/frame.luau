--!strict
-- One message of RCSP, the protocol of JieLi's chips: FE DC BA, flags, opcode, a length, the payload and EF.

export type Frame = { flags: number, opcode: number, payload: string }

local HEAD, TAIL = "\254\220\186", 0xEF
local HEADER = 7
local MOST = 1024 -- bytes of a payload

local M = { COMMAND = 0x80, WANTS_REPLY = 0x40 }

function M.encode(flags: number, opcode: number, payload: string): string
  return HEAD .. string.pack(">BBs2B", flags, opcode, payload, TAIL)
end

function M.isCommand(frame: Frame): boolean
  return bit32.btest(frame.flags, M.COMMAND)
end

-- Whether the headphones repeat a command until it is answered.
function M.wantsReply(frame: Frame): boolean
  return bit32.btest(frame.flags, M.WANTS_REPLY)
end

-- Finds the frames in bytes that arrive cut or joined at any place, and returns the bytes to put before the next ones.
function M.decode(buffer: string): ({ Frame }, string)
  local frames: { Frame } = {}

  while true do
    local start = string.find(buffer, HEAD, 1, true)

    if start == nil then
      return frames, string.sub(buffer, -#HEAD + 1) -- the mark itself may be cut
    end

    buffer = string.sub(buffer, start)

    if #buffer < HEADER then
      return frames, buffer
    end

    local flags, opcode, high, low = string.byte(buffer, #HEAD + 1, HEADER)
    local size = high * 256 + low
    local finish = HEADER + size + 1

    if size <= MOST and #buffer < finish then
      return frames, buffer
    elseif size <= MOST and string.byte(buffer, finish) == TAIL then
      table.insert(frames, { flags = flags, opcode = opcode, payload = string.sub(buffer, HEADER + 1, finish - 1) })
      buffer = string.sub(buffer, finish + 1)
    else
      buffer = string.sub(buffer, 2)
    end
  end
end

return table.freeze(M)
