--!strict
local bytes = require("./bytes.luau")
local frame = require("../lib/frame.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

-- The first command to a QCY H3 Pro, and a short answer.
local GREETING = "fedcbac003000601ffffffff00ef"
local ANSWER = "fedcba00c00003000700ef"

local WANT = {
  { flags = 0xC0, opcode = 0x03, payload = "\1\255\255\255\255\0" },
  { flags = 0, opcode = 0xC0, payload = "\0\7\0" },
}

check("the first command", bytes.hex(frame.encode(0xC0, 0x03, WANT[1].payload)), GREETING)
check("is a command", frame.isCommand(WANT[1]) and not frame.isCommand(WANT[2]), true)
check("wants a reply", frame.wantsReply(WANT[1]) and not frame.wantsReply(WANT[2]), true)

local function feedInPieces(stream: string, size: number): { frame.Frame }
  local found, rest: string = {}, ""

  for at = 1, #stream, size do
    local frames: { frame.Frame }
    frames, rest = frame.decode(rest .. string.sub(stream, at, at + size - 1))
    table.move(frames, 1, #frames, #found + 1, found)
  end

  return found
end

for name, stream in
  {
    joined = GREETING .. ANSWER,
    ["noise before"] = "00fefedc" .. GREETING .. ANSWER,
    ["wrong end"] = "fedcba00000001aabb" .. GREETING .. ANSWER,
    ["impossible length"] = "fedcba0000ffff" .. GREETING .. ANSWER,
  } :: { [string]: string }
do
  local data = bytes.of(stream)

  for size = 1, #data do
    check(`{name}, in pieces of {size}`, feedInPieces(data, size), WANT)
  end
end

testing.finish()
