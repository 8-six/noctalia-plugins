--!strict
-- Numbers with their units, and the severity of a threshold.

local testing = require("../../.tools/testing.luau")

local thresholds = require("../lib/thresholds.luau")
local types = require("../lib/types.luau")
local units = require("../lib/units.luau")

local check = testing.check

check("percent", units.format(42.123, { unit = "percent" }), "42.1%")
check("percent sep", units.format(42.123, { unit = "percent", separator = "," }), "42,1%")
check("short", units.format(15300, { unit = "short" }), "15.3K")
check("bytes", units.format(1536, { unit = "bytes" }), "1.5 KiB")
check("ms", units.format(250, { unit = "ms" }), "250 ms")
check("s", units.format(90, { unit = "s" }), "1.5 min")
check("decimals", units.format(3.14159, { unit = "none", decimals = 3 }), "3.142")
check("nil", units.format(nil, {}), "—")
check("brl", units.format(1234.5, { unit = "currencyBRL", separator = "," }), "R$ 1,23 mil")
check("unknown unit", units.format(5, { unit = "MWh" }), "5 MWh")
local steps: { types.Step } = { { color = "green" }, { value = 70, color = "orange" }, { value = 90, color = "red" } }

local function colorAt(value: number): string
  local step = thresholds.active(steps, value)
  return if step then step.color else "none"
end

check("step", colorAt(75), "orange")
check("step base", colorAt(10), "green")
check("step none", thresholds.active(nil, 1), nil)
check("severity red", thresholds.severityOf("semi-dark-red"), thresholds.CRITICAL)
check("severity yellow", thresholds.severityOf("light-yellow"), thresholds.WARNING)
check("severity ok", thresholds.severityOf("green"), thresholds.OK)
check("severity hex red", thresholds.severityOf("#ff0000"), thresholds.CRITICAL)
check("severity hex orange", thresholds.severityOf("#ff9830"), thresholds.WARNING)
check("percentunit", units.format(0.421, { unit = "percentunit" }), "42.1%")
check("start suffix", units.format(2048, { unit = "mbytes" }), "2 GiB")
check("microseconds", units.format(0.0002, { unit = "s" }), "200 µs")
check("custom suffix", units.format(5, { unit = "suffix:rpm" }), "5 rpm")
check("negative", units.format(-1500, {}), "-1.5K")
check("minus zero", units.format(-0.0001, { decimals = 1, unit = "none" }), "0.0")

check("thousands", units.number(495902, nil, nil), "495,902")
check("thousands, comma locale", units.number(-1234567.5, 1, ","), "-1.234.567,5")
check("under a thousand", units.number(999, nil, nil), "999")
check("comma decimals", units.number(8.2, nil, ","), "8,2")

testing.finish()
