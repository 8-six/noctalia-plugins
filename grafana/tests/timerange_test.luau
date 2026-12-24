--!strict

local testing = require("../../.tools/testing.luau")

local timerange = require("../lib/timerange.luau")

local check = testing.check

local function iso(ms: number?): string
  return if ms then timerange.formatIso(ms) else "nil"
end

check("iso", timerange.parseIso("2026-11-17T17:14:31.313Z"), 1794935671313)
check("iso date", timerange.parseIso("1970-01-02"), 86400000)
check("iso offset", timerange.parseIso("1970-01-01T00:00:00-03:00"), 10800000)
check("formatIso", timerange.formatIso(1794935671313), "2026-11-17T17:14:31.313Z")
local now = 1794935671313
check("now-6h", timerange.parse("now-6h", false, now), now - 6 * 3600000)
check("now", timerange.parse("now", true, now), now)
check("epoch ms", timerange.parse("1700000000000", false, now), 1700000000000)
check("epoch s", timerange.parse("1700000000", false, now), 1700000000000)
-- now/d at UTC-3 is the local midnight.
local startLocal = timerange.parse("now/d", false, now, -3 * 3600000)
check("now/d", iso(startLocal), "2026-11-17T03:00:00.000Z")
check("now/d end", iso(timerange.parse("now/d", true, now, -3 * 3600000)), "2026-11-18T02:59:59.999Z")
check("now-1d/d", iso(timerange.parse("now-1d/d", false, now, 0)), "2026-11-16T00:00:00.000Z")
check("now/w", iso(timerange.parse("now/w", false, now, 0)), "2026-11-16T00:00:00.000Z") -- a Monday
check("now-1M", iso(timerange.parse("now-1M/M", false, now, 0)), "2026-10-01T00:00:00.000Z")
check("bad", timerange.parse("yesterday", false, now), nil)
local f, t = timerange.resolve("2026-11-17T17:14:31.313Z", "2026-12-17T17:14:31.313Z", now)
check("resolve", if f and t then t - f else nil, 30 * 86400000)
check("isRelative", timerange.isRelative("now-6h", "now"), true)
check("isRelative fixed", timerange.isRelative("2026-11-17", "2026-11-18"), false)

check("now-1y keeps the day", iso(timerange.parse("now-1y", false, now, 0)), "2025-11-17T17:14:31.313Z")
check("now/h end", iso(timerange.parse("now/h", true, now, 0)), "2026-11-17T17:59:59.999Z")
check("broken tail", timerange.parse("now-6x", false, now), nil)
check("shortLabel", timerange.shortLabel("now-24h", "now"), "24h")

testing.finish()
