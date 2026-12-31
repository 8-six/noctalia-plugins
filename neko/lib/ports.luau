--!strict
-- Whether a port of this computer is taken, from the tables in /proc/net.

local LISTENS, BOUND = "0A", "07" -- of TCP and UDP
local ANY = "^0+$"

local M = {}

-- As the kernel writes it: the bytes backwards, in hexadecimal.
local function address(ip: string): string
  local a, b, c, d = string.match(ip, "^(%d+)%.(%d+)%.(%d+)%.(%d+)$")

  return string.format("%02X%02X%02X%02X", tonumber(d) or 0, tonumber(c) or 0, tonumber(b) or 0, tonumber(a) or 0)
end

-- `tables` are the files tcp and tcp6, or udp and udp6.
function M.isTaken(tables: { string }, kind: "tcp" | "udp", ip: string, port: number): boolean
  local own, number = address(ip), string.format("%04X", port)
  local wanted = if kind == "tcp" then LISTENS else BOUND

  for _, content in tables do
    for where, at, state in string.gmatch(content, "\n%s*%d+: (%x+):(%x+) %x+:%x+ (%x+)") do
      if at == number and state == wanted and (where == own or string.find(where, ANY)) then
        return true
      end
    end
  end

  return false
end

return table.freeze(M)
