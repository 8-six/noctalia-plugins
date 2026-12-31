--!strict
-- Reads the text that `gdbus` writes for D-Bus values. A list, a tuple and a dictionary are tables, a variant is what is
-- in it, and bytes are a string.

local PAUSE = 2000 -- values between two calls of `onPause`

local ESCAPES: { [string]: string? } = { a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v" }

local M = {}

local function unescaped(words: string): string
  if not string.find(words, "\\", 1, true) then
    return words
  end

  words = string.gsub(words, "\\(%d%d%d)", function(octal)
    return string.char(tonumber(octal, 8) :: number)
  end)

  return (string.gsub(words, "\\(.)", function(letter)
    return ESCAPES[letter] or letter
  end))
end

-- nil for what is not such a value. `onPause` runs now and then in a long text, to let others work.
function M.parse(text: string, onPause: (() -> ())?): any
  local at, count = 1, 0
  local value: () -> any

  local function skip(pattern: string)
    at = select(2, string.find(text, `^{pattern}`, at)) :: any + 1
  end

  -- Up to the quote that is not escaped.
  local function quoted(): string
    local quote = string.sub(text, at, at)
    local finish = at + 1

    while true do
      finish = string.find(text, `[\\{quote}]`, finish) or error("no end of a string", 0)

      if string.byte(text, finish) ~= 92 then
        break
      end

      finish += 2
    end

    local words = string.sub(text, at + 1, finish - 1)
    at = finish + 1

    return unescaped(words)
  end

  local function bytes(): string
    local finish = string.find(text, "]", at, true) or error("no end of the bytes", 0)
    local found = {}

    for octet in string.gmatch(string.sub(text, at, finish), "0x(%x%x)") do
      table.insert(found, string.char(tonumber(octet, 16) :: number))
    end

    at = finish + 1

    return table.concat(found)
  end

  local function list(close: string): { any }
    local found = {}
    skip("[%[%(]%s*")

    while string.sub(text, at, at) ~= close do
      table.insert(found, value())
      skip("[%s,]*")
    end

    at += 1

    return found
  end

  local function dictionary(): { [any]: any }
    local found = {}
    skip("{%s*")

    while string.sub(text, at, at) ~= "}" do
      local key = value()
      skip("%s*:%s*")
      found[key] = value()
      skip("[%s,]*")
    end

    at += 1

    return found
  end

  local function word(): any
    local start, finish, name = string.find(text, "^(%a%w*)", at)

    if start == nil or finish == nil then
      error("not a value", 0)
    end

    at = finish + 1

    if name == "true" or name == "false" then
      return name == "true"
    elseif name == "b" and string.find(text, `^['"]`, at) then
      return quoted() .. "\0" -- the zero at the end is what makes them words, and is not written
    end

    skip("%s*") -- the name of a type

    return value()
  end

  local function number(): number?
    local digits = string.match(text, "^[%w%.%-%+]+", at) :: string
    at += #digits

    return tonumber(digits)
  end

  -- "@ay []" is the only place where no bytes are written like an empty list.
  local function typed(): any
    local kind = string.match(text, "^@(%S+)", at) :: string
    skip("@%S+%s+")
    local found = value()

    return if kind == "ay" and type(found) == "table" then "" else found
  end

  local openers: { [string]: () -> any } = {
    ["'"] = quoted,
    ['"'] = quoted,
    ["{"] = dictionary,
    ["@"] = typed,
    ["-"] = number,
    ["("] = function()
      return list(")")
    end,
    ["["] = function()
      return if string.find(text, "^%[byte ", at) then bytes() else list("]")
    end,
    ["<"] = function()
      at += 1
      local found = value()
      skip(">")

      return found
    end,
  }

  function value(): any
    count += 1

    if onPause and count % PAUSE == 0 then
      onPause()
    end

    local first = string.sub(text, at, at)
    local opener = openers[first] or if string.find(first, "%d") then number else word

    return opener()
  end

  local isRead, found = pcall(value)

  return if isRead then found else nil
end

-- The way to write bytes as an argument.
function M.bytes(data: string): string
  local octets = {}

  for i = 1, #data do
    octets[i] = string.format("0x%02x", string.byte(data, i))
  end

  return `[byte {table.concat(octets, ", ")}]`
end

return table.freeze(M)
