--!strict

local comparison = require("../lib/comparison.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function side(ja4: string?, headers: { comparison.Header }): comparison.Side
  return { url = "https://example.com/", status = 200, version = "HTTP/2.0", ja4 = ja4, headers = headers, size = 10 }
end

local left = side("t13d1516h2_8daaf6152771_d8a2da3f94cd", {
  { "User-Agent", "Browser" },
  { "accept", "*/*" },
  { "cookie", "sid=made-up; theme=dark" },
})
local right = side(nil, { { "accept", "*/*" }, { "user-agent", "curl/8" }, { "x-only", "1" } })
local rows: { [string]: comparison.Row } = {}

for _, row in comparison.rows(left, right) do
  rows[row.key] = row
end

check("the same status is the same", rows.status.isSame, true)
check("without TLS there is no hello", rows.ja4.right, "")
check("the case of a name does not matter", rows["user-agent"].left, "Browser")
check("another value is a difference", rows["user-agent"].isSame, false)
check("the same value is not", rows.accept.isSame, true)
check("the order is compared", rows.order.right, "accept, user-agent, x-only")
check("a cookie is told by its names", rows.cookie.left, "sid, theme")
check("a header of one side is shown", rows["x-only"].left, "")

local long = "https://loja.example.com/api/produtos?page="
check(
  "long ones start near the difference",
  { comparison.near(long .. "1", long .. "2", 40) },
  { "…odutos?page=1", "…odutos?page=2" }
)
check("short ones stay whole", { comparison.near("abc", "abd", 40) }, { "abc", "abd" })
check(
  "no letter is cut",
  { comparison.near("aaaçbcdefghijklX", "aaaçbcdefghijklY", 4) },
  { "…çbcdefghijklX", "…çbcdefghijklY" }
)

testing.finish()
