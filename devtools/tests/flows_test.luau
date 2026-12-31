--!strict

local flows = require("../lib/flows.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function flow(number: number, changed: { [string]: any }?): flows.Flow
  local made: any = {
    number = tostring(number),
    profile = "p1",
    method = "GET",
    scheme = "https",
    host = "shop.example.com",
    path = "/",
    status = 200,
    kind = "html",
    size = 10,
    startedAt = number * 100,
    duration = 100,
  }

  for field, value in changed or {} do
    made[field] = value
  end

  return made
end

local list: { flows.Flow } = {}
flows.merge(list, { flow(1), flow(2, { path = "/api/items", kind = "json" }) })
flows.merge(list, { flow(1, { status = 404 }), flow(3, { profile = "p2" }) })
check("an answer updates its request", { #list, list[1].status }, { 3, 404 })

local function numbers(found: { flows.Flow }): string
  local text = ""

  for _, one in found do
    text ..= one.number
  end

  return text
end

check("the errors", numbers((flows.matching(list, "errors", "", nil, 9))), "1")
check("the API", numbers((flows.matching(list, "api", "", nil, 9))), "2")
check("the pages of one profile", numbers((flows.matching(list, "pages", "", "p2", 9))), "3")
check("every word has to match", numbers((flows.matching(list, "all", "SHOP 404", nil, 9))), "1")

local newest, count = flows.matching(list, "all", "", nil, 2)
check("the newest are shown, in their order", numbers(newest), "23")
check("and all are counted", count, 3)
check("the errors are counted", flows.errors(list), 1)
check("each starts where the time says", flows.waterfall({ flow(1), flow(3, { duration = 200 }) }), {
  { left = 0, width = 0.25 },
  { left = 0.5, width = 0.5 },
})

for i = 4, 500 do
  flows.merge(list, { flow(i) })
end

check("the oldest go", { #list, list[1].number }, { 400, "101" })

testing.finish()
