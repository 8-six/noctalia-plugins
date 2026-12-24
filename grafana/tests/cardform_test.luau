--!strict
-- What a form refuses to save.

local testing = require("../../.tools/testing.luau")

local cardform = require("../lib/cardform.luau")

local check = testing.check
local NOW = 1_750_000_000_000

local function problems(changes: { [string]: any }, low: number?, high: number?): cardform.Problems
  local fields: any = { decimals = "", min = "", max = "", from = "now-6h", to = "now" }

  for name, value in changes do
    fields[name] = value
  end

  return cardform.problems(fields, low, high, NOW)
end

check("a number is read with a comma or a point", { cardform.number(" 1,5 "), cardform.number("-2") }, { 1.5, -2 })
check("what is not a number stays as typed", { cardform.number("abc"), cardform.number("") }, { "abc", "" })
check("empty fields are fine", problems({}), {})
check("letters are not a number", problems({ decimals = "abc", min = "x" }), { decimals = "number", min = "number" })
check("decimals are few and whole", problems({ decimals = 1.5 }), { decimals = "decimals" })
check("the least is under the most", problems({ min = 90, max = 10 }), { max = "order" })
check("a limit is compared with Grafana's", problems({ min = 200 }, 0, 100), { min = "order" })
check("a range has to be readable", problems({ from = "now-6hgarbage" }), { from = "moment" })
check("a range ends after it starts", problems({ from = "now", to = "now-1h" }), { to = "before" })

testing.finish()
