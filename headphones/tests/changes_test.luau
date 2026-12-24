--!strict

local testing = require("../../.tools/testing.luau")

local changes = require("../lib/changes.luau")
local sample = require("./sample.luau")

local check = testing.check

local function change(key: string, value: any): changes.Change
  return { address = "a", key = key, value = value }
end

local function values(list: { changes.Change }): { any }
  local found = {}

  for i, item in list do
    found[i] = item.value
  end

  return found
end

local queue = { change("game", true) }
queue[1].isSent = true
changes.add(queue, change("game", false))
changes.add(queue, change("balance", 40))
changes.add(queue, change("balance", 60))
check("the last value replaces one that waits, not one that left", values(queue), { true, false, 60 })
check("they go one at a time", changes.next(queue), nil)

queue[1].isDone = true
check("the next goes when the first is done", (changes.next(queue) :: any).value, false)
check("what is done leaves the list", changes.removeDone(queue), true)
check("and only that", values(queue), { false, 60 })

local taps = { change("key", { slot = "left_tap", ["function"] = "play" }) }
changes.add(taps, change("key", { slot = "right_tap", ["function"] = "next" }))
check("two buttons are two settings", #taps, 2)

local function shown(status: any, state: any, ...: changes.Change): any
  return changes.applied({ ... }, { sample.headset("a", status, state) })[1].state
end

check("the panel shows it at once", shown("ready", { game = false }, change("game", true)).game, true)
check("without the controls there is nothing to change", shown("restarting", {}, change("game", true)).game, nil)
check(
  "LDAC turns the second device off",
  shown("ready", { ldac = false, two_devices = true }, change("ldac", true)).two_devices,
  false
)
check("only on headphones that have one", shown("ready", { ldac = false }, change("ldac", true)).two_devices, nil)
check(
  "a button keeps the others",
  shown("ready", { keys = { left_tap = "none", right_tap = "next" } }, taps[1]).keys,
  { left_tap = "play", right_tap = "next" }
)
check("a timer starts full", shown("ready", {}, change("timer", 30)).timer, { minutes = 30, left = 30 })

local current = sample.headset("a", "ready", { game = false })
changes.applied({ change("game", true) }, { current })
check("what the headphones said stays as it was", current.state.game, false)

testing.finish()
