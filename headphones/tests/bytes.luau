--!strict
-- Bytes as the hexadecimal text that people write them in.

local M = {}

function M.of(hex: string): string
  return (string.gsub(hex, "%x%x", function(octet)
    return string.char(tonumber(octet, 16) :: number)
  end))
end

function M.hex(data: string): string
  return (string.gsub(data, ".", function(octet)
    return string.format("%02x", string.byte(octet))
  end))
end

return table.freeze(M)
