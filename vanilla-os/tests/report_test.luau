--!strict

local testing = require("../../.tools/testing.luau")

local container = require("../lib/container.luau")
local problem = require("../lib/problem.luau")
local report = require("../lib/report.luau")

local broken = container.new("apx-dev", { name = "Dev", stack = "arch", manager = "pacman" })
broken.problem = problem.new("gone")

local words = report.of({
  current = {
    phase = "failed",
    isChecking = false,
    isRestarting = false,
    isBlocked = true,
    checkedAt = 0,
    problem = { cause = "space", line = "no space left" },
    version = { root = "A", digest = "sha256:1" },
    schedule = "weekly",
    isSavingSchedule = false,
  },
  apps = nil,
  containers = { container.new(container.VSO), broken },
  told = {
    system = { step = 1, seconds = {}, lines = { { time = "10:00:00", text = "[Stage 0]" } } },
    logs = { ["apx-dev"] = { "Usage" } },
  },
  freeBytes = 1.25e9,
})

testing.check(
  "the whole report",
  words,
  table.concat({
    "Root: A, image sha256:1",
    "State: failed",
    "Problem: space: no space left",
    "Problem of the last check: none",
    "Last failure: none",
    "Last check: 1970-01-01 00:00 UTC",
    "Automatic updates: weekly, blocked",
    "Free in /var: 1.2 GB",
    "apx-dev (pacman): gone",
    "",
    "--- ABRoot",
    "10:00:00 [Stage 0]",
    "",
    "--- apx-dev",
    "Usage",
  }, "\n")
)
testing.finish()
