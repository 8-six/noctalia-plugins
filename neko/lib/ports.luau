--!strict
-- Whether a port of this computer is taken, from the tables in /proc/net.

local LISTENS, BOUND = "0A", "07" -- of TCP and UDP
local ANY = "^0+$"
local ADDRESS, REST = 32, 42 -- letters: of an address of IPv6, and up to the state of the line

local M = {}

-- As the kernel writes it: the bytes backwards, in hexadecimal.
local function address(ip: string): string
  local a, b, c, d = string.match(ip, "^(%d+)%.(%d+)%.(%d+)%.(%d+)$")

  return string.format("%02X%02X%02X%02X", tonumber(d) or 0, tonumber(c) or 0, tonumber(b) or 0, tonumber(a) or 0)
end

-- `tables` are the files tcp and tcp6, or udp and udp6. They have hundreds of lines on a busy computer, so only what is
-- around the port is read. The port of the other side has no address after it.
function M.isTaken(tables: { string }, kind: "tcp" | "udp", ip: string, port: number): boolean
  local own, number = address(ip), string.format(":%04X ", port)
  local wanted = if kind == "tcp" then LISTENS else BOUND

  for _, content in tables do
    local at = string.find(content, number, 1, true)

    while at do
      local where = string.match(string.sub(content, math.max(1, at - ADDRESS), at - 1), "(%x+)$")
      local state = string.match(string.sub(content, at + #number, at + #number + REST), "^%x+:%x+ (%x+)")

      if state == wanted and where and (where == own or string.find(where, ANY)) then
        return true
      end

      at = string.find(content, number, at + 1, true)
    end
  end

  return false
end

return table.freeze(M)
