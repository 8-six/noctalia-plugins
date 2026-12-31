--!strict
-- Text in other alphabets and back. What reads one answers nil when the text is not in it.

local LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local ENTITIES: { [string]: string? } =
  { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "…", mdash = "—", ndash = "–" }
local TO_ENTITIES: { [string]: string } =
  { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&#39;" }

local places: { [number]: number } = {}

for place = 1, #LETTERS do
  places[string.byte(LETTERS, place)] = place - 1
end

-- The alphabet of addresses and of a JWT.
places[string.byte("-")], places[string.byte("_")] = 62, 63

local M = {}

function M.toBase64(text: string): string
  local parts: { string } = {}

  local function letter(bits: number, shift: number): string
    local place = bit32.band(bit32.rshift(bits, shift), 63) + 1
    return string.sub(LETTERS, place, place)
  end

  for from = 1, #text, 3 do
    local one, two, three = string.byte(text, from, from + 2)
    local bits = one * 65536 + (two or 0) * 256 + (three or 0)
    table.insert(parts, letter(bits, 18) .. letter(bits, 12))
    table.insert(parts, if two then letter(bits, 6) else "=")
    table.insert(parts, if three then letter(bits, 0) else "=")
  end

  return table.concat(parts)
end

-- Both alphabets, with or without the padding, and with line breaks in it.
function M.fromBase64(text: string): string?
  local own = string.gsub(string.gsub(noctalia.string.trim(text), "%s*\n%s*", ""), "=+$", "")

  if own == "" or #own % 4 == 1 or string.find(own, "[^%w+/_-]") then
    return nil
  end

  local bytes = buffer.create(#own * 3 // 4)
  local bits, count, position = 0, 0, 0

  for i = 1, #own do
    bits = bit32.band(bits * 64 + places[string.byte(own, i)], 0xffffff)
    count += 6

    if count >= 8 then
      count -= 8
      buffer.writeu8(bytes, position, bit32.band(bit32.rshift(bits, count), 255))
      position += 1
    end
  end

  return buffer.tostring(bytes)
end

function M.toHex(text: string): string
  return (string.gsub(text, ".", function(letter)
    return string.format("%02x", string.byte(letter))
  end))
end

function M.fromHex(text: string): string?
  local own = string.gsub(string.gsub(text, "[%s:]+", ""), "^0x", "")

  if own == "" or #own % 2 == 1 or string.find(own, "%X") then
    return nil
  end

  return (string.gsub(own, "%x%x", function(pair)
    return string.char(tonumber(pair, 16) :: number)
  end))
end

function M.toPercent(text: string): string
  return (
    string.gsub(text, "[^%w%-%._~]", function(letter)
      return string.format("%%%02X", string.byte(letter))
    end)
  )
end

function M.fromPercent(text: string): string?
  if not string.find(text, "%%%x%x") then
    return nil
  end

  return (
    string.gsub(string.gsub(text, "+", " "), "%%(%x%x)", function(pair)
      return string.char(tonumber(pair, 16) :: number)
    end)
  )
end

function M.toHtml(text: string): string
  return (string.gsub(text, "[&<>\"']", TO_ENTITIES))
end

local function character(code: number?): string?
  return if code and code > 0 and code <= 0x10ffff then utf8.char(code) else nil
end

function M.fromHtml(text: string): string?
  local own, count = string.gsub(text, "&(#?[%w]+);", function(name)
    local hex, number = string.match(name, "^#[xX](%x+)$"), string.match(name, "^#(%d+)$")

    if hex then
      return character(tonumber(hex, 16)) :: any
    end

    return (if number then character(tonumber(number)) else ENTITIES[name]) :: any
  end)

  return if count > 0 then own else nil
end

-- Whether a person can read it, which tells what was in Base64 from a word that only looks like it.
function M.isReadable(text: string): boolean
  return text ~= "" and utf8.len(text) ~= nil and not string.find(text, "[%z\1-\8\11\12\14-\31\127]")
end

return table.freeze(M)
