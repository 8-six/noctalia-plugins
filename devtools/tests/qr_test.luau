--!strict

local qr = require("../lib/qr.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function sideOf(text: string): string?
  return string.match(qr.svg(text) or "", 'viewBox="0 0 (%d+)')
end

check("the smallest size", sideOf("https"), "29")
check("full to the last byte", sideOf(string.rep("a", 17)), "29")
check("the next size", sideOf(string.rep("a", 18)), "33")
check("the largest size", sideOf(string.rep("a", 858)), "105")
check("too long", qr.svg(string.rep("a", 859)), nil)

-- As other encoders draw it.
local modules: { string } = {}

for x, y in string.gmatch(qr.svg("https://example.c") or "", "M(%d+) (%d+)h") do
  if y == "4" then
    table.insert(modules, x)
  end
end

check("its first row", table.concat(modules, " "), "4 5 6 7 8 9 10 13 18 19 20 21 22 23 24")

testing.finish()
