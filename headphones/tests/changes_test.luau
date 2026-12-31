--!strict

local changes = require("../lib/changes.luau")
local headset = require("../lib/headset.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

local function change(key: string, value: any): changes.Change
  return { key = key, value = value }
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

changes.remove(queue, queue[1])
check("what is done leaves the list", values(queue), { false, 60 })

local taps = { change("key", { slot = "left_tap", ["function"] = "play" }) }
changes.add(taps, change("key", { slot = "right_tap", ["function"] = "next" }))
check("two buttons are two settings", #taps, 2)

local function shown(state: any, ...: changes.Change): any
  return changes.applied({ ... }, state)
end

check("the panel shows it at once", shown({ game = false }, change("game", true)).game, true)
check(
  "LDAC turns the second device off",
  shown({ ldac = false, two_devices = true }, change("ldac", true)).two_devices,
  false
)
check("only on headphones that have one", shown({ ldac = false }, change("ldac", true)).two_devices, nil)
check(
  "a button keeps the others",
  shown({ keys = { left_tap = "none", right_tap = "next" } }, taps[1]).keys,
  { left_tap = "play", right_tap = "next" }
)
check("a timer starts full", shown({}, change("timer", 30)).timer, { minutes = 30, left = 30 })

local state: headset.State = { battery = {}, keys = {}, game = false }
changes.applied({ change("game", true) }, state)
check("what the headphones said stays as it was", state.game, false)

testing.finish()
