--!strict
-- Small pure helpers.

local ID_ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789"
local ID_LENGTH = 6
local FNV_OFFSET = 2166136261
local UINT32 = 4294967296
local MAX_EXACT_INTEGER = 1e15

local UNIT_SECONDS: { [string]: number? } = {
  [""] = 1,
  ms = 0.001,
  s = 1,
  m = 60,
  h = 3600,
  d = 86400,
  w = 604800,
  M = 2592000,
  y = 31536000,
}

local DURATION_UNITS = table.freeze({
  { size = 604800, suffix = "w" },
  { size = 86400, suffix = "d" },
  { size = 3600, suffix = "h" },
  { size = 60, suffix = "m" },
  { size = 1, suffix = "s" },
})

local M = {}

local function copyDeep(value: any): any
  if type(value) ~= "table" then
    return value
  end

  local out: any = {}

  for k, v in value do
    out[k] = copyDeep(v)
  end

  return out
end

function M.deepCopy<T>(value: T): T
  return copyDeep(value)
end

function M.deepEqual(a: any, b: any): boolean
  if a == b then
    return true
  end

  if type(a) ~= "table" or type(b) ~= "table" then
    return false
  end

  for k, v in a do
    if not M.deepEqual(v, b[k]) then
      return false
    end
  end

  for k in b do
    if a[k] == nil then
      return false
    end
  end

  return true
end

-- JSON gives anything; these two turn "missing or wrong type" into an empty value.
function M.asTable(value: any): any
  return if type(value) == "table" then value else {}
end

function M.asText(value: any): string?
  return if type(value) == "string" and value ~= "" then value else nil
end

-- A short readable id that is not in `taken`.
function M.newId(prefix: string, taken: { [string]: boolean }): string
  while true do
    local letters = table.create(ID_LENGTH)

    for i = 1, ID_LENGTH do
      local n = math.random(1, #ID_ALPHABET)
      letters[i] = string.sub(ID_ALPHABET, n, n)
    end

    local id = `{prefix}{table.concat(letters)}`

    if not taken[id] then
      return id
    end
  end
end

-- FNV-1a, 32 bits, in hex. The multiplication by 16777619 is split to stay exact in a double.
function M.hash(text: string): string
  local h = FNV_OFFSET

  for i = 1, #text do
    h = bit32.bxor(h, string.byte(text, i))
    h = (bit32.lshift(h, 24) + bit32.lshift(h, 8) + h * 0x93) % UINT32
  end

  return string.format("%08x", h)
end

function M.trim(text: string): string
  return string.match(text, "^%s*(.-)%s*$") or text
end

function M.split(text: string, separator: string): { string }
  return if text == "" then {} else string.split(text, separator)
end

function M.encodeUrl(text: string): string
  return (
    string.gsub(text, "[^%w%-%._~]", function(c: string): string
      return string.format("%%%02X", string.byte(c))
    end)
  )
end

-- A Grafana duration ("30s", "5m", "1d") in seconds.
function M.parseDuration(value: any): number?
  if type(value) == "number" then
    return value
  end

  if type(value) ~= "string" then
    return nil
  end

  local amount, unit = string.match(M.trim(value), "^(%d+%.?%d*)%s*(%a*)$")
  local n = tonumber(amount)
  local size = UNIT_SECONDS[unit or ""]

  return if n and size then n * size else nil
end

function M.formatDuration(seconds: number): string
  for _, unit in DURATION_UNITS do
    if seconds >= unit.size and seconds % unit.size == 0 then
      return `{seconds // unit.size}{unit.suffix}`
    end
  end

  return `{math.floor(seconds)}s`
end

-- Whole seconds since `thenMs`, or nil when there was no such moment.
function M.ageSeconds(nowMs: number, thenMs: number?): number?
  if thenMs == nil or thenMs <= 0 then
    return nil
  end

  return math.max(0, (nowMs - thenMs) // 1000)
end

function M.isWhole(value: number): boolean
  return value == math.floor(value) and math.abs(value) < MAX_EXACT_INTEGER
end

-- One line of at most `limit` bytes, cut on a character boundary.
function M.shorten(text: string, limit: number): string
  local line = string.gsub(text, "%s+", " ")

  if #line <= limit then
    return line
  end

  local cut = limit

  while cut > 0 and bit32.band(string.byte(line, cut + 1), 0xC0) == 0x80 do
    cut -= 1
  end

  return `{string.sub(line, 1, cut)}…`
end

return table.freeze(M)
