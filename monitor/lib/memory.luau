--!strict
-- Memory and swap, as /proc/meminfo tells them.

export type Memory = {
  totalBytes: number,
  usedBytes: number,
  cacheBytes: number, -- given back when a program needs it
  swapTotalBytes: number,
  swapUsedBytes: number,
}

local KILOBYTE = 1024

local M = {}

function M.parse(meminfo: string): Memory
  local bytes: { [string]: number? } = {}

  for name, value in string.gmatch(meminfo, "([%w_%(%)]+):%s+(%d+)") do
    bytes[name] = (tonumber(value) or 0) * KILOBYTE
  end

  local total, available = bytes.MemTotal or 0, bytes.MemAvailable or 0
  local swap = bytes.SwapTotal or 0

  return {
    totalBytes = total,
    usedBytes = total - available,
    cacheBytes = math.max(available - (bytes.MemFree or 0), 0),
    swapTotalBytes = swap,
    swapUsedBytes = swap - (bytes.SwapFree or 0),
  }
end

-- `part` of `whole`, and nothing of what is not there.
function M.share(part: number, whole: number): number
  return if whole > 0 then part / whole else 0
end

return table.freeze(M)
