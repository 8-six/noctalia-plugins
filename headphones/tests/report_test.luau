--!strict

local testing = require("../../.tools/testing.luau")

local report = require("../lib/report.luau")
local sample = require("./sample.luau")

local check = testing.check

local failed = sample.headset("02:00:00:00:00:01", "failed", { firmware = "1.0.4" })
failed.error = "/org/bluez/hci0/dev_02_00_00_00_00_01: no answer from 02:00:00:00:00:01"
local text = report.text(failed, "0.1.0")

check("it has what a maintainer asks for", {
  string.find(text, "plugin: 0.1.0", 1, true) ~= nil,
  string.find(text, "headphones: QCY H3 Pro", 1, true) ~= nil,
  string.find(text, "status: failed", 1, true) ~= nil,
  string.find(text, "1.0.4", 1, true) ~= nil,
}, { true, true, true, true })
check(
  "the problem stays, without the address",
  string.match(text, "problem: ([^\n]+)"),
  "/org/bluez/hci0/dev_(address): no answer from (address)"
)

testing.finish()
