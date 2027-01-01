--!strict
-- Large JSON read in turns is the same as what the host reads at once.

local testing = require("../../.tools/testing.luau")

local json = require("../lib/json.luau")

local check = testing.check

-- The host gets only flat lists of numbers, and lists of one string.
noctalia.json.decode = function(text: string): any
  local inside = string.match(text, '^%["(.*)"%]$')

  if inside then
    local plain = string.gsub(inside, "\\(.%x?%x?%x?%x?)", function(mark: string): string
      return if string.sub(mark, 1, 1) == "u" then utf8.char(tonumber(string.sub(mark, 2), 16) or 0) else mark
    end)
    return { plain }
  end

  local list: { any } = {}
  local count = 0

  for item in string.gmatch(string.sub(text, 2, -2) .. ",", "%s*([^,]*)%s*,") do
    local word = string.match(item, "^(%S+)%s*$")
    count += 1
    list[count] = tonumber(word)

    if word == nil or (list[count] == nil and word ~= "null") then
      return nil
    end
  end

  return list
end

-- Spaces at the end bring a short text to the size that is read in turns.
local PADDING = string.rep(" ", 40000)

local function read(text: string): any
  return json.decode(text .. PADDING)
end

check("numbers", read("[1, 2.5,-3e2 ,null, 4, null]"), { 1, 2.5, -300, nil :: any, 4 })
check(
  "an object",
  read('{"a": {"b": [], "c": {}}, "d": true, "e": false, "f": null}'),
  { a = { b = {}, c = {} }, d = true, e = false }
)
check(
  "strings",
  read([[["a,b", "\"x\",", "\\", "é \u00e9", "", "]}"]
]]),
  { "a,b", '"x",', "\\", "é é", "", "]}" }
)
check("a mixed list", read('[1, "a", [2], {"b": 3}, null, 4]'), { 1, "a", { 2 }, { b = 3 }, nil :: any, 4 } :: { any })
check("a word", read("  true"), true)

for _, text in { "<html>", "[1, 2", '{"a" 1}', '{"a": 1]', "[1] x", '["a" "b"]', "[1,,2]", "nope", '{"a": "b}', "" } do
  check(`not JSON: {text}`, read(text), nil)
end

local numbers: { string } = {}

for i = 1, 30000 do
  numbers[i] = if i % 1000 == 0 then "null" else tostring(i)
end

local long = json.decode(`\{"times": [{table.concat(numbers, ",")}], "last": "z"}`)
check(
  "a slice ends where the next begins",
  { long.times[1], long.times[29999], long.last },
  { 1, 29999, "z" } :: { any }
)

local isWhole = true

for i = 1, 30000 do
  isWhole = isWhole and long.times[i] == (if i % 1000 == 0 then nil else i)
end

check("nothing moves", isWhole, true)
check("too deep", read(string.rep("[", 5000)), nil)

testing.finish()
