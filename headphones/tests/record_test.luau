--!strict
local bytes = require("./bytes.luau")
local record = require("../lib/record.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

check("a record", bytes.hex(record.encode(0x17, "\1\5\0")), "1703010500")
check("a packet", bytes.hex(record.packet(0x0C, "\099")), "ff030c0163")
check("two records", record.decode(bytes.of("0c01630902010203")), {
  { id = 0x0C, value = "\099" },
  { id = 0x09, value = "\1\2" },
})
check("stops at an empty one", record.decode(bytes.of("0c0163090010")), { { id = 0x0C, value = "\099" } })
check("stops at a cut one", record.decode(bytes.of("0c01630905ff")), { { id = 0x0C, value = "\099" } })
check("a packet is read", record.decodePacket(bytes.of("ff030c0163")), { { id = 0x0C, value = "\099" } })
check("not a packet", record.decodePacket(bytes.of("fe030c0163")), {})
check(
  "a longer packet than it says",
  record.decodePacket(bytes.of("ff030c01630901ff")),
  { { id = 0x0C, value = "\099" } }
)
check("native records", record.decodeNative(bytes.of("0200640205010000")), {
  { id = 0, value = "\100" },
  { id = 5, value = "\1" },
})
check("a cut native record", record.decodeNative(bytes.of("020064090501")), { { id = 0, value = "\100" } })

testing.finish()
