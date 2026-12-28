--!strict
-- The network that leads to the Internet, from /proc/net/route, and its address, from /proc/net/fib_trie.

local HEADER = "Iface"
local LOCAL = "/32 host LOCAL"
local NONE = "00000000"

type Route = { interface: string, destination: number, mask: number, metric: number, isDefault: boolean }

local M = {}

local function number(hex: string): number
  return tonumber(hex, 16) or 0
end

local function parse(route: string): { Route }
  local routes: { Route } = {}

  for line in string.gmatch(route, "[^\n]+") do
    local fields = string.split((string.gsub(line, "%s+", " ")), " ")

    if #fields >= 8 and fields[1] ~= HEADER then
      table.insert(routes, {
        interface = fields[1],
        destination = number(fields[2]),
        mask = number(fields[8]),
        metric = tonumber(fields[7]) or 0,
        isDefault = fields[2] == NONE and fields[8] == NONE,
      })
    end
  end

  return routes
end

-- The kernel writes the first byte last.
local function addressNumber(address: string): number
  local a, b, c, d = string.match(address, "^(%d+)%.(%d+)%.(%d+)%.(%d+)$")

  return (tonumber(a) or 0) + (tonumber(b) or 0) * 2 ^ 8 + (tonumber(c) or 0) * 2 ^ 16 + (tonumber(d) or 0) * 2 ^ 24
end

-- Of several, the one that the kernel prefers.
function M.interface(route: string): string?
  local best: Route? = nil

  for _, one in parse(route) do
    if one.isDefault and (best == nil or one.metric < best.metric) then
      best = one
    end
  end

  return if best then best.interface else nil
end

-- The one of this computer in a network that the interface is on.
function M.address(route: string, trie: string, interface: string): string?
  local routes = parse(route)
  local last: string? = nil

  for line in string.gmatch(trie, "[^\n]+") do
    last = string.match(line, "|%-%- ([%d%.]+)") or last

    if last and string.find(line, LOCAL, 1, true) then
      local address = addressNumber(last)

      for _, one in routes do
        if one.interface == interface and not one.isDefault and bit32.band(address, one.mask) == one.destination then
          return last
        end
      end
    end
  end

  return nil
end

return table.freeze(M)
