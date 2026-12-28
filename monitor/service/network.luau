--!strict
-- The interface that leads to the Internet, for the details of the network.

local route = require("../lib/route.luau")
local sample = require("../lib/sample.luau")

local ROUTE, TRIE = "/proc/net/route", "/proc/net/fib_trie"

local M = {}

function M.link(): sample.Link?
  local routes = noctalia.readFile(ROUTE) or ""
  local interface = route.interface(routes)

  if interface == nil then
    return nil
  end

  local folder = `/sys/class/net/{interface}`

  local function number(name: string): number?
    return tonumber((string.gsub(noctalia.readFile(`{folder}/{name}`) or "", "%s+", "")))
  end

  local megabits = number("speed") -- a wireless one has none, and one without a cable says -1

  return {
    interface = interface,
    address = route.address(routes, noctalia.readFile(TRIE) or "", interface),
    megabits = if megabits and megabits > 0 then megabits else nil,
    receivedBytes = number("statistics/rx_bytes") or 0,
    sentBytes = number("statistics/tx_bytes") or 0,
  }
end

return table.freeze(M)
