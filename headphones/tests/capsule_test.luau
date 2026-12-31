--!strict
local bytes = require("./bytes.luau")
local capsule = require("../lib/capsule.luau")
local headset = require("../lib/headset.luau")
local record = require("../lib/record.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

-- The header and the six bands that SOUNDPEATS puts before the ones of the user.
local TUNING = "000000"
  .. "1400a8fd6e00"
  .. "32009cff3200"
  .. "dc00b4fb3c00"
  .. "840364006400"
  .. "f00af4015000"
  .. "401fa8fdb400"

local encoded = capsule.encodeCurve({ preset = "custom", gains = { 1, 0, 0, 0, 0, 0, 0, 0, 0, -6 } }) :: string
local hex = bytes.hex(encoded)
-- 31 Hz at +1 dB and 16 kHz at -6 dB, both with a quality of 1.8.
check("the tuning and the first gain", string.sub(hex, 1, #TUNING + 12), TUNING .. "1f006400b400")
check("the last gain", string.sub(hex, -12), "803ea8fdb400")
check("the size", #encoded, 99)

for _, name in capsule.FEATURES.equalizer.presets do
  check(`{name} is read back`, capsule.curveOf(capsule.encodeCurve({ preset = name }) :: string), { preset = name })
end

local own: headset.Curve = { preset = "custom", gains = { 1, -2.5, 0, 0, 0, 0, 0, 0, 3, -6 } }
check("a curve is read back", capsule.curveOf(capsule.encodeCurve(own) :: string), own)
check("another tuning", capsule.curveOf("\0\0\0\021" .. string.sub(encoded, 5)), { preset = "" })
check("zeros", capsule.curveOf(string.rep("\0", 99)), { preset = "" })
check("nothing", capsule.curveOf(""), { preset = "" })
check("over the limit", capsule.encodeCurve({ preset = "custom", gains = { 7, 0, 0, 0, 0, 0, 0, 0, 0, 0 } }), nil)
check("an unknown preset", capsule.encodeCurve({ preset = "jazz" }), nil)

check("the firmware", capsule.firmwareOf("SPTS04PRO_20240501_V12\0"), "SPTS04PRO_20240501_V12")
check("another model", capsule.firmwareOf("OTHER_1"), nil)
check("the equalizer of the Pro+", capsule.hasEqualizer("SPTS04PRO_20240501_V12"), true)
check("the equalizer of the Pro", capsule.hasEqualizer("SPTS04_20240101_V10"), false)

local state: headset.State = { battery = {}, keys = {} }
capsule.takeBattery(state, "\020\143\0")
check("the charge", state.battery, { left = { level = 20, charging = false }, right = { level = 15, charging = true } })
capsule.takeGestures(state, "\1\6\9\11\7\1")
check("the touches", state.keys, { left_tap = "volume_down", left_hold = "noise" })

check("which record has the noise", capsule.take(state, bytes.of("ff090c016309010210012302")), record.NOISE_SIMPLE)
check("noise cancelling", state.noise, { mode = "anc" })
check("the game mode and the touches", { state.game, state.touch }, { false, true })
capsule.take(state, record.packet(record.NOISE_SIMPLE, "\161"))
check("any transparency", state.noise, { mode = "transparency" })
check("the other format", capsule.take(state, record.packet(record.NOISE, "\2\0\0")), record.NOISE)
check("its mode", state.noise, { mode = "off" })
check("no noise in it", capsule.take(state, record.packet(record.LDAC, "\1")), nil)
check("LDAC", state.ldac, true)

local function sent(key: string, value: any, noise: number?): string?
  local found = capsule.encode(key, value, noise or record.NOISE_SIMPLE)

  return if found then bytes.hex(record.packet(found.id, found.value)) else nil
end

check("transparency is sent", sent("noise", { mode = "transparency" }), "ff030c01a5")
check("in the other format", sent("noise", { mode = "transparency" }, record.NOISE), "ff051703030104")
check("the game mode is sent", sent("game", true), "ff03090101")
check("touch goes the other way around", sent("touch", false), "ff03100101")
check("refuses a balance", sent("balance", 50), nil)
check("a touch", bytes.hex(capsule.encodeGesture({ slot = "left_triple", ["function"] = "none" }) or ""), "0500")
check("refuses a button", capsule.encodeGesture({ slot = "multi_tap", ["function"] = "play" }), nil)

testing.finish()
