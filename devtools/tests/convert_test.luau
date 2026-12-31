--!strict

local convert = require("../lib/convert.luau")
local encoding = require("../lib/encoding.luau")
local facts = require("../lib/facts.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function valueOf(list: { facts.Fact }?, name: string): string?
  for _, fact in list or {} do
    if fact.name == name then
      return fact.value
    end
  end

  return nil
end

local function ids(text: string): string
  local names: { string } = {}

  for i, step in convert.guess(text) do
    names[i] = step.id
  end

  return table.concat(names, " ")
end

-- The alphabets

check("base64", encoding.toBase64("any carnal pleas"), "YW55IGNhcm5hbCBwbGVhcw==")
check("base64 without padding", encoding.fromBase64("YW55IGNhcm5hbCBwbGVhcw"), "any carnal pleas")
check("base64 with breaks", encoding.fromBase64("YW55\nIGNh\n"), "any ca")
check("base64 of addresses", encoding.fromBase64("_-8"), "\255\239")
check("not base64", encoding.fromBase64("a price"), nil)
check("every byte", encoding.fromBase64(encoding.toBase64("\0\1\254\255")), "\0\1\254\255")
check("hex", encoding.fromHex(encoding.toHex("ação")), "ação")
check("half a byte", encoding.fromHex("abc"), nil)
check("percent", encoding.fromPercent("a%C3%A7%C3%A3o+boa"), "ação boa")
check("to percent", encoding.toPercent("ação boa"), "a%C3%A7%C3%A3o%20boa")
check("html", encoding.fromHtml("R$ 1 &amp; &#231;&#xe3; &lt;b&gt;"), "R$ 1 & çã <b>")
check("an unknown entity", encoding.fromHtml("&nada; &amp;"), "&nada; &")

-- The kinds

check("json", convert.kind(' {"a": 1}'), "json")
check("a link", convert.kind("https://example.com/a?b=1"), "link")
check("an address", convert.kind("198.51.100.0/24"), "address")
check("a color", convert.kind("#ff8800"), "color")
check("seconds", convert.kind("1800000000"), "time")
check("milliseconds", convert.kind("1800000000000"), "time")
check("a date", convert.kind("2027-01-15T08:00:00Z"), "time")
check("a phone is no time", convert.kind("99999999999999999999"), "text")
check("a schedule", convert.kind("*/15 8-18 * * mon-fri"), "cron")
check("a hash", convert.kind("d41d8cd98f00b204e9800998ecf8427e"), "hash")
check("percent alone", convert.kind("a%20b"), "percent")
check("hidden text", convert.kind("eyJhIjoxfQ=="), "base64")
check("a word is no base64", convert.kind("password"), "text")
check("words", convert.kind("a price"), "text")
check("a command", convert.kind("curl https://example.com"), "curl")

-- The steps

check("json in base64", ids("eyJhIjoxfQ=="), "from_base64 pretty")
check("percent in base64", ids(encoding.toBase64('%7B"a"%3A1%7D')), "from_base64 from_percent pretty")
check("nothing to do", ids("a price"), "")
check(
  "pretty keeps the order and the numbers",
  convert.run('{"b":199.90,"a":[1,{}],"c":"x, \\"y\\": {"}', { { id = "pretty", value = "" } }),
  '{\n  "b": 199.90,\n  "a": [\n    1,\n    {}\n  ],\n  "c": "x, \\"y\\": {"\n}'
)
check("compact", convert.run('{ "a": [ 1, 2 ] }', { { id = "compact", value = "" } }), '{"a":[1,2]}')
check("half a string", convert.run('{"a": "b\\', { { id = "pretty", value = "" } }), '{"a": "b\\')

local token = `{encoding.toBase64('{"alg":"HS256"}')}.{encoding.toBase64('{"sub":"1","exp":1800000000}')}.c2ln`
token = string.gsub(token, "=", "")
check("a token", convert.kind(token), "jwt")
check(
  "when a token ends",
  string.match(convert.run(token, convert.guess(token)), '"expires": "([^"]+)"'),
  "2027-01-15T08:00:00Z"
)

local text, failed = convert.run("a price", { { id = "to_hex", value = "" }, { id = "pretty", value = "" } })
check("what came before the failure", text, "61207072696365")
check("the step that failed", failed, 2)
check("steps of a file", #convert.steps({ { id = "md5" }, { id = "rm" }, 3 }), 1)

noctalia.json.decode = function()
  return { items = { { sku = "A", price = 1 }, { sku = "B" } }, total = 2 }
end

local function pick(path: string): string
  return (convert.run("{}", { { id = "pick", value = path } }))
end

check("one value", pick(".items[0].sku"), "A")
check("one of each", pick("$.items[].price"), "[\n  1\n]")
check("a name in quotes", pick('["total"]'), "2")
check("nothing there", select(2, convert.run("{}", { { id = "pick", value = ".none" } })), 1)
check("no way at all", select(2, convert.run("{}", { { id = "pick", value = ".a b" } })), 1)

-- The facts

check("seconds of a date with a zone", valueOf(facts.time("2027-01-15T05:00:00-03:00"), "unix"), "1800000000")
check("a day", valueOf(facts.time("2027-01-15"), "unix"), "1799971200")
check("no date", facts.time("2027-01-15 at noon"), nil)
check("a mask", valueOf(facts.address("10.1.2.3/20"), "mask"), "255.255.240.0")
check("the first", valueOf(facts.address("10.1.2.3/20"), "first"), "10.1.0.1")
check("the last", valueOf(facts.address("10.1.2.3/20"), "last"), "10.1.15.254")
check("how many", valueOf(facts.address("10.1.2.3/20"), "hosts"), "4094")
check("two alone", valueOf(facts.address("10.0.0.0/31"), "hosts"), "2")
check("everything", valueOf(facts.address("10.0.0.0/0"), "broadcast"), "255.255.255.255")
check("too large", facts.address("10.0.0.256"), nil)
check("hsl", valueOf(facts.color("#ff8800"), "hsl"), "hsl(32, 100%, 50%)")
check("short hex", valueOf(facts.color("#f80"), "rgb"), "rgb(255, 136, 0)")
check("gray", valueOf(facts.color("rgb(128, 128, 128)"), "hsl"), "hsl(0, 0%, 50%)")

-- From Friday, January 15 2027, 08:00.
local NOW = 1800000000

check("the next quarter", (facts.cron("*/15 * * * *", NOW) or {})[1].value, "2027-01-15 08:15 Fri")
check("on Monday", (facts.cron("0 9 * * 1", NOW) or {})[1].value, "2027-01-18 09:00 Mon")
check("Sunday is 7 too", (facts.cron("0 9 * * 7", NOW) or {})[1].value, "2027-01-17 09:00 Sun")
check("a day or a weekday", (facts.cron("0 0 20 * sat", NOW) or {})[1].value, "2027-01-16 00:00 Sat")
check("a rare day", (facts.cron("0 0 29 2 *", NOW) or {})[1].value, "2028-02-29 00:00 Tue")
check("a name", (facts.cron("@monthly", NOW) or {})[1].value, "2027-02-01 00:00 Mon")
check("never", facts.cron("0 0 31 2 *", NOW), nil)
check("no schedule", facts.cron("60 * * * *", NOW), nil)
check("a parameter", valueOf(facts.link("https://example.com/a%20b?q=fone+azul&x=%7B1%7D#top"), "q"), "fone azul")
check("its path", valueOf(facts.link("https://example.com/a%20b"), "path"), "/a b")
check("no link", facts.link("example.com/a"), nil)

testing.finish()
