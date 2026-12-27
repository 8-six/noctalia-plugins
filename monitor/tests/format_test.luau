--!strict

local testing = require("../../.tools/testing.luau")

local format = require("../lib/format.luau")

local check = testing.check

local separator = "."
local host = noctalia :: any

host.tr = function(): string
  return separator
end

check("bytes", format.bytes(12), "12 B")
check("a unit changes before four digits", format.bytes(1000), "1 kB")
check("one decimal for what is small", format.bytes(1.5 * 1024 ^ 3), "1.5 GB")
check("none for what is large", format.bytes(412 * 1024 ^ 3), "412 GB")
check("an idle network is at zero", format.rate(800), "0 B/s")
check("a rate", format.rate(2048), "2 kB/s")
check("a share", format.percent(0.256), "26%")
check("degrees", format.degrees(54.6), "55 °C")
check("no sensor", format.degrees(nil), "–")
check("minutes", format.duration(125), "2 min")
check("whole hours", format.duration(7200), "2 h")
check("hours", format.duration(7380), "2 h 3 min")
check("days leave out the minutes", format.duration(273600), "3 d 4 h")

separator = ","
check("the language's separator", format.percent(0.041, 1), "4,1%")

testing.finish()
