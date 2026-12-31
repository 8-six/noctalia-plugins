--!strict
-- The settings of QCY's headphones on the air. A record is an id, a length and a value, the same for JieLi's chips and,
-- after FF and a length, for the others.

export type Record = { id: number, value: string }

local HEADER = 2
local MARK = 0xFF

local M = {
  GAME = 0x09,
  NOISE_SIMPLE = 0x0C,
  TOUCH_OFF = 0x10,
  TIMER = 0x14,
  NOISE = 0x17,
  LANGUAGE = 0x19,
  PROMPT_VOLUME = 0x1D,
  IDLE_POWER_OFF = 0x1F,
  EQUALIZER = 0x22,
  LDAC = 0x23,
  TWO_DEVICES = 0x24,
  SPATIAL = 0x2D,
  REQUEST = 0xFE,
}

function M.encode(id: number, value: string): string
  return string.pack("<Bs1", id, value)
end

function M.packet(id: number, value: string): string
  return string.pack("<Bs1", MARK, M.encode(id, value))
end

-- Up to the first that is empty or cut.
function M.decode(data: string): { Record }
  local records: { Record } = {}
  local at = 1

  while at + HEADER <= #data do
    local id, size = string.byte(data, at, at + 1)
    local finish = at + HEADER + size - 1

    if size == 0 or finish > #data then
      break
    end

    table.insert(records, { id = id, value = string.sub(data, at + HEADER, finish) })
    at = finish + 1
  end

  return records
end

function M.decodePacket(packet: string): { Record }
  if #packet < HEADER or string.byte(packet) ~= MARK then
    return {}
  end

  return M.decode(string.sub(packet, HEADER + 1, HEADER + string.byte(packet, 2)))
end

-- The records of JieLi's own commands: a length that counts the id, the id and a value.
function M.decodeNative(data: string): { Record }
  local records: { Record } = {}
  local at = 1

  while at < #data do
    local size, id = string.byte(data, at, at + 1)

    if size == 0 or at + size > #data then
      break
    end

    table.insert(records, { id = id, value = string.sub(data, at + HEADER, at + size) })
    at += size + 1
  end

  return records
end

return table.freeze(M)
