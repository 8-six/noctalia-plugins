--!strict

local testing = require("../../.tools/testing.luau")

local limits = require("../lib/limits.luau")

local check = testing.check
local NOON = 1798804800 -- 2027-01-01 12:00 in UTC

local function answer(rates: any): any
  return {
    type = "control_response",
    response = {
      subtype = "success",
      response = { subscription_type = "team", rate_limits_available = true, rate_limits = rates },
    },
  }
end

local function read(rates: any): limits.Limits
  local reply = limits.read(answer(rates)) :: limits.Reply

  return reply.limits :: limits.Limits
end

check("a time in UTC", limits.seconds("2027-01-01T12:00:00.123456+00:00"), NOON)
check("a time with Z", limits.seconds("2027-01-01T12:00:00Z"), NOON)
check("a time of another zone", limits.seconds("2027-01-01T09:00:00-03:00"), NOON)
check("no time", limits.seconds("soon"), nil)

local full = read({
  five_hour = { utilization = 62, resets_at = "2027-01-01T13:20:00Z" },
  seven_day = { utilization = 138, resets_at = "2027-01-05T12:00:00Z" },
  seven_day_opus = { utilization = 10 },
  model_scoped = { { display_name = "Fable", utilization = 51, resets_at = "2027-01-05T12:00:00Z" } },
  extra_usage = { is_enabled = true, monthly_limit = 5000, used_credits = 1250, currency = "USD" },
})

check("five hours", full.five, { share = 0.62, resetsAt = NOON + 4800 })
check("never more than full", (full.week :: limits.Window).share, 1)
check("the list wins over the old fields", { #full.models, full.models[1].name :: any }, { 1, "Fable" })
check("cents become dollars", full.extra, { used = 12.5, limit = 50, currency = "USD" })

local old = read({ seven_day_opus = { utilization = 10 }, extra_usage = { is_enabled = false } })
check("the old fields without a list", old.models[1].name, "Opus")
check("a window that the plan does not have", old.five, nil)
check("extra usage that is off", old.extra, nil)

local away = limits.read(answer(nil)) :: limits.Reply
check("a plan whose limits did not come", { away.hasPlan, away.limits == nil }, { true, true })
check("the plan", away.plan, "team")
check("an error", limits.read({ response = { subtype = "error" } }), nil)
check("no answer", limits.read(nil), nil)

local window: limits.Window = { share = 0.62, resetsAt = NOON + 3600 }
check("a window goes on", limits.current(window, NOON).share, 0.62)
check("and is empty once it is over", limits.current(window, NOON + 3600), { share = 0 })
check("four of five hours are over", limits.pace(window, limits.FIVE_HOURS, NOON), 0.8)
check("no pace without an end", limits.pace({ share = 0 }, limits.WEEK, NOON), nil)

testing.finish()
