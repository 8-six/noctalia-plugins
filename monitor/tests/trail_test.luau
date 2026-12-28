--!strict

local testing = require("../../.tools/testing.luau")

local process = require("../lib/process.luau")
local trails = require("../lib/trail.luau")

local check = testing.check

local function running(pid: number, start: string, cpu: number): process.Process
  return {
    pid = pid,
    start = start,
    name = "foot",
    app = "foot",
    command = "foot",
    user = "ana",
    threads = 1,
    memory = 10,
    cpu = cpu,
  }
end

local first = running(1, "5", 0.25)
local trail = trails.after({}, { first })
local second = { running(1, "5", 0.5), running(2, "9", 0.25) }
trail = trails.after(trail, second)

check("one process, oldest first", trails.sum(trail, { first }).cpu, { 0.25, 0.5 })
check("a process that came later counts from then", trails.sum(trail, second).cpu, { 0.25, 0.75 })
check("in any order", trails.sum(trail, { second[2], second[1] }).cpu, { 0.25, 0.75 })
check("memory adds up too", trails.sum(trail, second).memory, { 10, 20 })

trail = trails.after(trail, { running(1, "80", 0.125) })
check("another process with the same pid starts over", trails.sum(trail, { running(1, "80", 0) }).cpu, { 0.125 })
check("a process that ended is forgotten", trails.sum(trail, second).cpu, {})

testing.finish()
