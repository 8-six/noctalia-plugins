--!strict
local gvariant = require("../lib/gvariant.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

check("a dictionary", gvariant.parse("({'a': <true>, 'b': <uint16 23>, 'c': <int16 -50>, 'd': <1.5>},)"), {
  { a = true, b = 23, c = -50, d = 1.5 },
})
check("strings", gvariant.parse([[('it\'s', "it's", 'a\\b', objectpath '/org/bluez')]]), {
  "it's",
  "it's",
  [[a\b]],
  "/org/bluez",
})
check("empty containers", gvariant.parse("(@as [], @a{sv} {}, @ay [])"), { {}, {}, "" } :: { any })
check("bytes", gvariant.parse("<[byte 0xfe, 0xdc, 0x00]>"), "\254\220\0")
check("bytes that end in a zero", gvariant.parse([[<b'\376ab\n\'c'>]]), "\254ab\n'c\0")
check("only a zero", gvariant.parse("<b''>"), "\0")
check("numbers as keys", gvariant.parse("{uint16 21020: <[byte 0x01, 0x02]>}"), { [21020] = "\1\2" })
check("nothing to read", gvariant.parse("Monitoring signals"), nil)
check("a cut text", gvariant.parse("({'a': <true>"), nil)
check("bytes to write", gvariant.bytes("\254\0a"), "[byte 0xfe, 0x00, 0x61]")

local pauses = 0
gvariant.parse(`[{string.rep("1, ", 5000)}2]`, function()
  pauses += 1
end)
check("a long text pauses", pauses, 2)

testing.finish()
