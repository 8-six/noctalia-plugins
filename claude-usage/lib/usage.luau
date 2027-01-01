--!strict
-- What an account used on this computer, from the lines that service/scan.luau prints.

local prices = require("./prices.luau")

export type Family = { name: string, tokens: number }
-- `tokens` leaves out what was read again from the cache, which is most of it and costs little.
export type Span = {
  tokens: number,
  cached: number,
  cost: number,
  isPartial: boolean, -- some model has no known price
  added: number, -- lines
  removed: number,
}
export type Usage = {
  today: Span,
  week: Span,
  families: { Family }, -- of today, the largest first
  sessions: { string }, -- the folders that Claude Code is open in
  last: string?, -- the time of the last answer, in UTC
}

local M = {}

local function span(): Span
  return { tokens = 0, cached = 0, cost = 0, isPartial = false, added = 0, removed = 0 }
end

function M.empty(): Usage
  return { today = span(), week = span(), families = {}, sessions = {}, last = nil }
end

-- "Opus", or the whole name of what is not a Claude.
function M.family(model: string): string
  local version = prices.version(model)
  local name = if version then string.match(version, "^%l+") else nil

  return if name then string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2) else model
end

-- The week has today in it, too.
local function spansOf(usage: Usage, slot: string): { Span }
  return if slot == "today" then { usage.today, usage.week } else { usage.week }
end

local function addTokens(usage: Usage, parts: { string }, families: { [string]: number? })
  local slot, model = parts[2], parts[3]
  local tokens: prices.Tokens = {
    input = tonumber(parts[6]) or 0,
    output = tonumber(parts[7]) or 0,
    cacheRead = tonumber(parts[8]) or 0,
    cacheShort = tonumber(parts[9]) or 0,
    cacheLong = tonumber(parts[10]) or 0,
  }
  local sum = tokens.input + tokens.output + tokens.cacheShort + tokens.cacheLong
  local cost = prices.cost(model, tokens, parts[4] == "long", parts[5] == "fast")

  -- The answers that Claude Code writes itself have a model in angle brackets and no tokens.
  if sum + tokens.cacheRead == 0 then
    return
  end

  for _, one in spansOf(usage, slot) do
    one.tokens += sum
    one.cached += tokens.cacheRead
    one.cost += cost or 0
    one.isPartial = one.isPartial or cost == nil
  end

  if slot == "today" then
    local name = M.family(model)
    families[name] = (families[name] or 0) + sum
  end
end

local function sorted(families: { [string]: number? }): { Family }
  local list: { Family } = {}

  for name, tokens in families do
    table.insert(list, { name = name, tokens = tokens :: number })
  end

  table.sort(list, function(a: Family, b: Family)
    return if a.tokens == b.tokens then a.name < b.name else a.tokens > b.tokens
  end)

  return list
end

local function addLines(usage: Usage, parts: { string })
  for _, one in spansOf(usage, parts[2]) do
    one.added += tonumber(parts[3]) or 0
    one.removed += tonumber(parts[4]) or 0
  end
end

function M.read(output: string): Usage
  local usage = M.empty()
  local families: { [string]: number? } = {}

  for line in string.gmatch(output, "[^\n]+") do
    local parts = string.split(line, "\t")
    local kind, value = parts[1], parts[2] or ""

    if kind == "use" and #parts == 10 then
      addTokens(usage, parts, families)
    elseif kind == "lines" and #parts == 4 then
      addLines(usage, parts)
    elseif kind == "last" and value ~= "" then
      usage.last = value
    elseif kind == "session" then
      table.insert(usage.sessions, string.match(value, "([^/]+)/*$") or value)
    end
  end

  usage.families = sorted(families)
  table.sort(usage.sessions)

  return usage
end

return table.freeze(M)
