--!strict
-- Splits a line as a shell does, without running or expanding anything.

local ESCAPES: { [string]: string? } = { n = "\n", r = "\r", t = "\t" }

local M = {}

-- What a backslash at `at` of a quoted text stands for, and how many letters that took. nil when it is only a backslash.
local function escaped(line: string, at: number, quote: string, isAnsi: boolean): (string?, number)
  local after = string.sub(line, at + 1, at + 1)

  if not isAnsi then
    if quote == "'" or not string.find(after, '["\\$`\n]') then
      return nil, 1
    end

    return if after == "\n" then "" else after, 2
  end

  local code = if after == "u" then tonumber(string.sub(line, at + 2, at + 5), 16) else nil

  if code then
    return utf8.char(code), 6
  end

  return ESCAPES[after] or after, 2
end

-- From after the opening quote. Returns the text, and the position after the closing one.
local function quoted(line: string, from: number, quote: string, isAnsi: boolean): (string, number)
  local parts: { string } = {}
  local position = from

  while position <= #line do
    local letter = string.sub(line, position, position)

    if letter == quote then
      return table.concat(parts), position + 1
    end

    local text, size = nil, 1

    if letter == "\\" then
      text, size = escaped(line, position, quote, isAnsi)
    end

    table.insert(parts, text or letter)
    position += size
  end

  return table.concat(parts), position
end

function M.split(line: string): { string }
  local words: { string } = {}
  local word: string? = nil
  local position = 1

  while position <= #line do
    local letter = string.sub(line, position, position)

    if string.find(letter, "%s") then
      if word then
        table.insert(words, word)
      end

      word = nil
      position += 1
    elseif letter == "'" or letter == '"' then
      local text, after = quoted(line, position + 1, letter, false)
      word, position = (word or "") .. text, after
    elseif string.sub(line, position, position + 1) == "$'" then
      local text, after = quoted(line, position + 2, "'", true)
      word, position = (word or "") .. text, after
    elseif letter == "\\" then
      local after = string.sub(line, position + 1, position + 1)
      word = if after == "\n" then word else (word or "") .. after
      position += 2
    else
      local plain = string.match(line, "^[^%s'\"\\$]+", position) or letter
      word = (word or "") .. plain
      position += #plain
    end
  end

  if word then
    table.insert(words, word)
  end

  return words
end

return table.freeze(M)
