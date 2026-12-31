--!strict
-- The SOUNDPEATS Capsule3 Pro+ on the air. Its settings are packets of records on one characteristic, and the charge,
-- the touches and the equalizer have one each.

local filter = require("./filter.luau")
local h3pro = require("./h3pro.luau")
local headset = require("./headset.luau")
local record = require("./record.luau")

type Curve = headset.Curve
type State = headset.State

local FAMILY, PRO_PLUS = "SPTS04", "SPTS04PRO" -- the Capsule3 Pro is of the family too, tuned differently
local ON, OFF = 1, 2
local SIMPLE_ANC, SIMPLE_TRANSPARENCY = 0x63, 0xA5
local SIDES = { "left", "right", "case" }

local FREQUENCIES = { 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 }
local LIMIT = 6
local CUSTOM_QUALITY, PRESET_QUALITY = 1.8, 0.8
local DEFAULT = "default"
local HEADER = "\0\0\0" -- an index and a master gain, both 0 in SOUNDPEATS' app
local BAND = 6 -- bytes

-- What SOUNDPEATS writes before the bands of the user.
local TUNING: { filter.Band } = {
  { frequency = 20, gain = -6, quality = 1.1 },
  { frequency = 50, gain = -1, quality = 0.5 },
  { frequency = 220, gain = -11, quality = 0.6 },
  { frequency = 900, gain = 1, quality = 1 },
  { frequency = 2800, gain = 5, quality = 0.8 },
  { frequency = 8000, gain = -6, quality = 1.8 },
}

local CURVES: { [string]: { number } } = {
  default = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
  bass = { 2, 2, 2, 2, 1, 0, 0, 0, 0, 0 },
  less_bass = { -3, -2, -2, -2, -1, 0, 0, 0, 0, 0 },
  treble = { 0, 0, 0, 0, 0, 0, 1, 3, 2, 0 },
  electronic = { 1, 2, 3, 2, 0, -1, 0, 2, 2, 0 },
  pop = { -4, -1, 1, 2, 1, 0, -2, -1, -2, 0 },
  classical = { 1, 2, 2, 2, 1, -1, -1, -2, -3, 0 },
  rock = { -2, 2, 2, 3, 2, -3, 1, 3, 2, 0 },
  folk = { -1, -3, -1, -1, 0, 1, 1, -2, -3, 0 },
  acg = { 1, 2, 2, 2, 1, 1, 3, -1, -2, 3 },
  hifi = { 1, 2, 3, -5, 2, 1, 2, -1, 1, 3 },
  voice = { -12, -12, 1, 2, 1, 1, 2, 4, -12, -12 },
}

local GESTURES: { [string]: number } = {
  left_tap = 1,
  right_tap = 2,
  left_double = 3,
  right_double = 4,
  left_triple = 5,
  right_triple = 6,
  left_hold = 9,
  right_hold = 10,
}

local FEATURES: headset.Features = {
  scenes = {},
  equalizer = {
    limit = LIMIT,
    frequencies = FREQUENCIES,
    presets = {
      DEFAULT,
      "bass",
      "less_bass",
      "treble",
      "electronic",
      "pop",
      "classical",
      "rock",
      "folk",
      "acg",
      "hifi",
      "voice",
    },
    curves = CURVES :: { [string]: { number }? },
  },
  keys = {
    "left_tap",
    "right_tap",
    "left_double",
    "right_double",
    "left_triple",
    "right_triple",
    "left_hold",
    "right_hold",
  },
  functions = { "none", "play", "previous", "next", "volume_up", "volume_down", "noise", "game", "assistant" },
}

local M = {
  NAME = "SOUNDPEATS Capsule3 Pro+",
  FEATURES = FEATURES,
  RESTARTS = { "ldac", "two_devices" },
}

-- nil when this is another model with the same name.
function M.firmwareOf(value: string): string?
  local version = string.gsub(value, "%z", "")

  return if string.sub(version, 1, #FAMILY) == FAMILY then version else nil
end

-- The curve would be another in the rest of the family.
function M.hasEqualizer(firmware: string): boolean
  return string.sub(firmware, 1, #PRO_PLUS) == PRO_PLUS
end

function M.takeBattery(state: State, value: string)
  local levels: { [string]: headset.Battery? } = {}

  for i, side in SIDES do
    local encoded = string.byte(value, i)
    levels[side] = if encoded then headset.batteryOf(encoded) else nil
  end

  state.battery = levels
end

function M.takeGestures(state: State, value: string)
  local keys: { [string]: string? } = {}

  for at = 1, #value - 1, 2 do
    local gesture, code = string.byte(value, at, at + 1)

    for slot, known in GESTURES do
      if known == gesture then
        keys[slot] = headset.functionName(code)
      end
    end
  end

  state.keys = keys
end

-- Other models of the family have several values for a mode, and all those of transparency start with A.
local function simpleNoise(value: number): headset.Noise
  if value == OFF then
    return { mode = "off" }
  end

  return { mode = if value // 16 == SIMPLE_TRANSPARENCY // 16 then "transparency" else "anc" }
end

-- Returns the record that this firmware has for the noise, when it is among them.
function M.take(state: State, packet: string): number?
  local noise: number? = nil

  for _, found in record.decodePacket(packet) do
    local first = string.byte(found.value)

    if found.id == record.NOISE_SIMPLE then
      state.noise, noise = simpleNoise(first), found.id
    elseif found.id == record.NOISE then
      local decoded = h3pro.noiseOf(found.value)

      if decoded then
        state.noise, noise = { mode = decoded.mode }, found.id
      end
    elseif found.id == record.GAME then
      state.game = first == ON
    elseif found.id == record.TOUCH_OFF then
      state.touch = first ~= ON
    elseif found.id == record.LDAC then
      state.ldac = first == 1
    elseif found.id == record.TWO_DEVICES then
      state.two_devices = first == 1
    end
  end

  return noise
end

-- The settings that the earbuds announce when they change. `noise` is the record that this firmware has for it.
function M.encode(key: string, value: any, noise: number): record.Record?
  if key == "game" then
    return { id = record.GAME, value = string.char(if value == true then ON else OFF) }
  elseif key == "touch" then
    return { id = record.TOUCH_OFF, value = string.char(if value == true then OFF else ON) } -- whether it is off
  elseif key ~= "noise" then
    return nil
  elseif noise == record.NOISE then
    return h3pro.encode("noise", { mode = value.mode })
  end

  local codes: { [string]: number } = { anc = SIMPLE_ANC, transparency = SIMPLE_TRANSPARENCY, off = OFF }
  local code = codes[value.mode]

  return if code then { id = noise, value = string.char(code) } else nil
end

function M.encodeGesture(assignment: { slot: string, ["function"]: string }): string?
  local gesture, code = GESTURES[assignment.slot], headset.functionCode(assignment["function"])

  return if gesture and code then string.char(gesture, code) else nil
end

local function encodeBand(band: filter.Band): string
  return string.pack("<I2i2I2", band.frequency, filter.hundredths(band.gain), filter.hundredths(band.quality))
end

function M.encodeCurve(curve: Curve): string?
  local preset = CURVES[curve.preset]
  local gains = preset or curve.gains

  if gains == nil or #gains ~= #FREQUENCIES then
    return nil
  end

  local quality = if preset and curve.preset ~= DEFAULT then PRESET_QUALITY else CUSTOM_QUALITY
  local parts = { HEADER }

  for _, band in TUNING do
    table.insert(parts, encodeBand(band))
  end

  for i, frequency in FREQUENCIES do
    if preset == nil and math.abs(gains[i]) > LIMIT then
      return nil
    end

    table.insert(parts, encodeBand({ frequency = frequency, gain = gains[i], quality = quality }))
  end

  return table.concat(parts)
end

-- An empty preset is a curve that is not one of these.
function M.curveOf(value: string): Curve
  local flat = M.encodeCurve({ preset = DEFAULT }) :: string
  local own = #HEADER + #TUNING * BAND

  if #value ~= #flat or string.sub(value, 1, own) ~= string.sub(flat, 1, own) then
    return { preset = "" }
  end

  for name in CURVES do
    if value == M.encodeCurve({ preset = name }) then
      return { preset = name }
    end
  end

  local gains: { number } = {}

  for at = own + 1, #value, BAND do
    table.insert(gains, (string.unpack("<i2", value, at + 2) :: number) / 100)
  end

  return { preset = "custom", gains = gains }
end

return table.freeze(M)
