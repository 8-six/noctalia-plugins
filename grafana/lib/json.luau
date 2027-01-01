--!strict
-- Reads JSON of several megabytes in turns. The host's own decoder is faster, but it takes the whole text at once and
-- a large answer does not fit in the 25 ms of a callback. So this walks the text, hands over to the host what is small,
-- and cuts long lists of numbers, which are most of a data frame, into slices. Patterns look at the clock for each
-- character in Noctalia, so that only plain searches go over the text.

local turns = require("../shared/turns.luau")

type Reader = (text: string, at: number, depth: number) -> (any, number)

local SMALL = 32 * 1024 -- what the host decodes in one go, in less than a millisecond
local MAX_DEPTH = 200
local BREATHE_EVERY = 64 -- values between two looks at the clock
local WORDS: { [string]: any } = { ["true"] = true, ["false"] = false }

local M = {}

local read: Reader

local function fail(at: number): never
  error(`invalid JSON at {at}`, 0)
end

local function skipSpace(text: string, at: number): number
  local byte = string.byte(text, at) or fail(at)

  return if byte > 32 then at else string.find(text, "[^ \t\r\n]", at) or fail(at)
end

-- Is there an odd number of backslashes before this quote?
local function isEscaped(text: string, quote: number): boolean
  local at = quote - 1

  while string.byte(text, at) == 92 do
    at -= 1
  end

  return (quote - at) % 2 == 0
end

local function hasNested(slice: string): boolean
  return string.find(slice, '"', 1, true) ~= nil
    or string.find(slice, "[", 1, true) ~= nil
    or string.find(slice, "{", 1, true) ~= nil
end

local function readString(text: string, at: number): (string, number)
  local close = string.find(text, '"', at + 1, true) or fail(at)
  local content = string.sub(text, at + 1, close - 1)

  if string.find(content, "\\", 1, true) == nil then
    return content, close + 1
  end

  while isEscaped(text, close) do
    close = string.find(text, '"', close + 1, true) or fail(at)
  end

  local decoded = noctalia.json.decode(`[{string.sub(text, at, close)}]`)

  return if decoded then decoded[1] else fail(at), close + 1
end

local function readWord(text: string, at: number): (any, number)
  local word = string.match(text, "^[%w%.%+%-]+", at) or fail(at)
  local number = tonumber(word)

  if number == nil and WORDS[word] == nil and word ~= "null" then
    fail(at)
  end

  return if number then number else WORDS[word], at + #word
end

-- A list without strings, lists or objects inside, from its "[" to its "]"; nil when there is one.
local function readFlat(text: string, at: number, close: number): { any }?
  local list: { any } = {}
  local count, from = 0, at + 1

  while from < close do
    local comma = if close - from > SMALL then string.find(text, ",", from + SMALL, true) else nil
    local stop = if comma and comma < close then comma else close
    local slice = string.sub(text, from, stop - 1)

    if hasNested(slice) then
      return nil
    end

    -- The zero marks the end: a list that ends in null is shorter than it says.
    local decoded = noctalia.json.decode(`[{slice},0]`) or fail(from)
    local size = table.maxn(decoded) - 1

    for i = 1, size do
      list[count + i] = decoded[i]
    end

    count, from = count + size, stop + 1
    turns.breathe()
  end

  return list
end

local function readList(text: string, at: number, depth: number): ({ any }, number)
  local first = skipSpace(text, at + 1)
  local byte = string.byte(text, first)

  if byte == 93 then
    return {}, first + 1
  end

  if byte ~= 34 and byte ~= 91 and byte ~= 123 then
    local close = string.find(text, "]", first, true) or fail(at)
    local flat = readFlat(text, at, close)

    if flat then
      return flat, close + 1
    end
  end

  local list: { any } = {}
  local count, next = 0, first

  while true do
    count += 1
    list[count], next = read(text, next, depth)
    next = skipSpace(text, next)
    local mark = string.byte(text, next)
    next += 1

    if mark == 93 then
      return list, next
    elseif mark ~= 44 then
      fail(next - 1)
    end

    if count % BREATHE_EVERY == 0 then
      turns.breathe()
    end
  end
end

local function readObject(text: string, at: number, depth: number): ({ [string]: any }, number)
  local object: { [string]: any } = {}
  local next = skipSpace(text, at + 1)

  if string.byte(text, next) == 125 then
    return object, next + 1
  end

  while true do
    next = skipSpace(text, next)

    if string.byte(text, next) ~= 34 then
      fail(next)
    end

    local key: string
    key, next = readString(text, next)
    next = skipSpace(text, next)

    if string.byte(text, next) ~= 58 then
      fail(next)
    end

    object[key], next = read(text, next + 1, depth)
    next = skipSpace(text, next)
    local mark = string.byte(text, next)
    next += 1

    if mark == 125 then
      turns.breathe()
      return object, next
    elseif mark ~= 44 then
      fail(next - 1)
    end
  end
end

function read(text: string, from: number, depth: number): (any, number)
  local at = skipSpace(text, from)
  local byte = string.byte(text, at)

  if depth > MAX_DEPTH then
    fail(at)
  elseif byte == 34 then
    return readString(text, at)
  elseif byte == 91 then
    return readList(text, at, depth + 1)
  elseif byte == 123 then
    return readObject(text, at, depth + 1)
  end

  return readWord(text, at)
end

-- The value, or nil when the text is not JSON. In a job of `turns` it takes as many as it needs.
function M.decode(text: string): any
  if #text <= SMALL then
    return (noctalia.json.decode(text))
  end

  local isFine, value, next = pcall(read, text, 1, 0)

  if not isFine then
    -- Only a fault of the text is an answer. The others, such as a lack of memory, are for who asked.
    return if string.find(tostring(value), "^invalid JSON") then nil else error(value, 0)
  end

  return if string.find(text, "[^ \t\r\n]", next) then nil else value
end

return table.freeze(M)
