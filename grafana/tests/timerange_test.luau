--!strict
-- Time expressions to moments, with rounding and local offsets.

local testing = require("../../.tools/testing.luau")

local timerange = require("../lib/timerange.luau")

local check = testing.check

local function iso(ms: number?): string
  return if ms then `{os.date("!%Y-%m-%dT%H:%M:%S", ms // 1000)}.{string.format("%03d", ms % 1000)}Z` else "nil"
end

local now = 1794935671313
check("iso", timerange.parse("2026-11-17T17:14:31.313Z", false, now), 1794935671313)
check("iso date", timerange.parse("1970-01-02", false, now), 86400000)
check("iso offset", timerange.parse("1970-01-01T00:00:00-03:00", false, now), 10800000)
check("now-6h", timerange.parse("now-6h", false, now), now - 6 * 3600000)
check("now", timerange.parse("now", true, now), now)
check("epoch ms", timerange.parse("1700000000000", false, now), 1700000000000)
check("epoch s", timerange.parse("1700000000", false, now), 1700000000000)
-- now/d at UTC-3 is the local midnight.
local startLocal = timerange.parse("now/d", false, now, -3 * 3600000)
check("now/d", iso(startLocal), "2026-11-17T03:00:00.000Z")
check("now/d end", iso(timerange.parse("now/d", true, now, -3 * 3600000)), "2026-11-18T02:59:59.999Z")
local utcParts = { year = 2026, month = 11, day = 18, hour = 1, min = 30, sec = 0 }
local hereParts = { year = 2026, month = 11, day = 17, hour = 22, min = 30, sec = 0 }
check("the offset of UTC-3", timerange.offsetBetween(hereParts, utcParts), -3 * 3600000)
check("no offset in UTC", timerange.offsetBetween(utcParts, utcParts), 0)
check("now-1d/d", iso(timerange.parse("now-1d/d", false, now, 0)), "2026-11-16T00:00:00.000Z")
check("now/w", iso(timerange.parse("now/w", false, now, 0)), "2026-11-16T00:00:00.000Z") -- a Monday
check("now-1M", iso(timerange.parse("now-1M/M", false, now, 0)), "2026-10-01T00:00:00.000Z")
check("bad", timerange.parse("yesterday", false, now), nil)
local span = timerange.resolve("2026-11-17T17:14:31.313Z", "2026-12-17T17:14:31.313Z", now)
check("resolve", if span then span.toMs - span.fromMs else nil, 2592000000)
check("a range that ends before it starts is none", timerange.resolve("now", "now-1h", now), nil)
check("isRelative", timerange.isRelative("now-6h", "now"), true)
check("isRelative fixed", timerange.isRelative("2026-11-17", "2026-11-18"), false)

check("now-1y keeps the day", iso(timerange.parse("now-1y", false, now, 0)), "2025-11-17T17:14:31.313Z")
check("now/h end", iso(timerange.parse("now/h", true, now, 0)), "2026-11-17T17:59:59.999Z")
check("broken tail", timerange.parse("now-6x", false, now), nil)
check("shortLabel", timerange.shortLabel("now-24h", "now"), "24h")

testing.finish()
