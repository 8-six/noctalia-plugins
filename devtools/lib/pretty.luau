--!strict
-- A body as lines to show. JSON gets line breaks and indents; anything else keeps its own lines.

export type Kind = "text" | "string" | "number" | "mark"
export type Line = { indent: number, name: string?, text: string, kind: Kind, isLit: boolean? } -- lit when it is the one to look at

local MOST_LINES = 400
local MOST_TEXT = 60000 -- so that one body takes a few milliseconds
local MOST_WIDTH = 400
local TAB = "  "

local M = {}

-- The first `most` bytes, without half a letter at the end.
local function cut(text: string, most: number): string
  return if #text > most then string.sub(text, 1, (utf8.offset(text, 0, most) or most) - 1) else text
end

local function short(text: string): string
  return if #text > MOST_WIDTH then cut(text, MOST_WIDTH) .. "…" else text
end

local function plain(text: string): ({ Line }, boolean)
  local list: { Line } = {}

  for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
    if #list == MOST_LINES then
      return list, true
    end

    table.insert(list, { indent = 0, text = short((string.gsub(line, "\t", TAB))), kind = "text" :: Kind })
  end

  if #list > 0 and list[#list].text == "" then
    table.remove(list)
  end

  return list, false
end

-- The position after the string that begins at `from`, or nil when it does not end.
local function afterString(text: string, from: number): number?
  local position = from + 1

  while true do
    local found = string.find(text, '["\\]', position)

    if found == nil then
      return nil
    elseif string.sub(text, found, found) == '"' then
      return found + 1
    end

    position = found + 2
  end
end

-- One value without parts, such as `12` or `"a"`. nil at anything else.
local function scalar(text: string, from: number): (string?, Kind, number)
  if string.sub(text, from, from) == '"' then
    local after = afterString(text, from)

    return if after then string.sub(text, from, after - 1) else nil, "string", after or from
  end

  local word = string.match(text, "^[%w%.%+%-]+", from)

  return word, "number", from + #(word or "")
end

type Writer = { list: { Line }, indent: number, name: string? }

local function add(writer: Writer, words: string, kind: Kind)
  table.insert(writer.list, { indent = writer.indent, name = writer.name, text = short(words), kind = kind })
  writer.name = nil
end

-- A bracket or a comma. Returns the position after it, or nil when there is none at `at`.
local function mark(writer: Writer, text: string, at: number): number?
  local letter = string.sub(text, at, at)

  if letter == "{" or letter == "[" then
    local closing, after = string.match(text, "^%s*([}%]])()", at + 1)

    if closing then
      add(writer, letter .. closing, "mark")
      return tonumber(after)
    end

    add(writer, letter, "mark")
    writer.indent += 1
  elseif letter == "}" or letter == "]" then
    writer.indent = math.max(0, writer.indent - 1)
    add(writer, letter, "mark")
  elseif letter == "," and #writer.list > 0 then
    writer.list[#writer.list].text ..= ","
  else
    return nil
  end

  return at + 1
end

-- nil when it is not JSON.
local function json(text: string): ({ Line }?, boolean)
  local writer: Writer = { list = {}, indent = 0, name = nil }
  local position = string.find(text, "%S")

  while position and #writer.list < MOST_LINES do
    local after = mark(writer, text, position)

    if after == nil then
      local value, kind, ending = scalar(text, position)

      if value == nil then
        return nil, false
      end

      local colon = tonumber((string.match(text, "^%s*:()", ending)))

      if colon and kind == "string" then
        writer.name, after = value, colon
      else
        add(writer, value, kind)
        after = ending
      end
    end

    position = string.find(text, "%S", after)
  end

  return writer.list, position ~= nil
end

-- The lines, and whether there is more than they show.
function M.lines(text: string): ({ Line }, boolean)
  local shown = cut(text, MOST_TEXT)

  if string.find(shown, "^%s*[{%[]") then
    local list, isCut = json(shown)

    if list then
      return list, isCut or #shown < #text
    end
  end

  local list, isCut = plain(shown)

  return list, isCut or #shown < #text
end

return table.freeze(M)
