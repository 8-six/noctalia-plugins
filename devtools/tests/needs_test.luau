--!strict

local needs = require("../lib/needs.luau")
local requests = require("../lib/requests.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local request = requests.new()
request.url, request.session = "https://example.com/api", "shop"
request.headers = "accept: */*\nx-token: made-up\ncookie: sid=1; theme=dark"

local function told(units: { needs.Unit }?): string
  return if units then table.concat(units, ", ") else "refused"
end

local GOOD: needs.Sample = { status = 200, size = 1000, kind = "application/json" }
local BAD: needs.Sample = { status = 403, size = 100, kind = "text/html" }

check(
  "each header and each cookie is tried",
  told(needs.units(request)),
  "header accept, header x-token, cookie sid, cookie theme, session"
)
check(
  "a cookie goes, and the others stay",
  needs.without(request, { "cookie theme", "header accept" }).headers,
  "x-token: made-up\ncookie: sid=1"
)
check("the cookies of the profile go", needs.without(request, { "session" }).session, "")

local sent = 0
local removed = needs.find(request, function(tried)
  sent += 1
  local isGood = string.find(tried.headers, "x%-token") ~= nil and string.find(tried.headers, "sid=1") ~= nil

  return if isGood then GOOD else BAD
end)
check("what is needed stays", told(removed), "header accept, cookie theme, session")
check("each thing costs one request", sent, 7)

sent = 0
removed = needs.find(request, function()
  sent += 1
  return GOOD
end)
check("when nothing is needed two requests tell it", sent, 2)
check("and all can go", #(removed or {}), 5)

removed = needs.find(request, function()
  return { status = 429, size = 0, kind = "" }
end)
check("a site that refuses for the number ends it", told(removed), "refused")

check("an answer half as long is alike", needs.isAlike(GOOD, { status = 200, size = 500, kind = GOOD.kind }), true)
check("a much shorter one is not", needs.isAlike(GOOD, { status = 200, size = 100, kind = GOOD.kind }), false)

testing.finish()
