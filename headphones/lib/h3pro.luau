--!strict
-- The QCY H3 Pro on the air. JieLi's own commands have the battery, the buttons, the game mode and the balance, and
-- records inside a custom command have the rest.

local filter = require("./filter.luau")
local headset = require("./headset.luau")
local record = require("./record.luau")

type Curve = headset.Curve
type State = headset.State
type Preset = { name: string, index: number, gains: { number }, qualities: { number } }

local BATTERY, KEYS, GAME, BALANCE = 0, 2, 5, 12 -- the native records
local FIRMWARE, PRODUCT = 0x05, 0x0A -- in the answer to the greeting
local MAKER = "\028\082\065\119" -- QCY and the H3 Pro
local GAME_ON, GAME_OFF = 2, 1
local NO_FUNCTION = 0x7F
local NEVER = 0xFFFF -- minutes
local LONGEST_TIMER = 720
local DEFAULT, SPATIAL = "default", "spatial"

local FREQUENCIES = { 32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 }
local QUALITIES = { 0.4, 1.2, 1.5, 1.5, 1.2, 0.8, 1.2, 1.2, 1.2, 1.2 }
local LIMIT = 8
local CUSTOM_INDEX, CUSTOM_KIND, PEAK_KIND = 0xFF, 0xFF, 2
local BANDS_AT, BAND = 4, 7 -- in an encoded curve: where the bands start and the bytes of one
-- QCY's app turns a curve down when it goes over 4 dB, or over 8 above this frequency, and leaves half a dB.
local LOUDEST, TREBLE, HEADROOM = 4, 1500, 0.5
local PRESET_MASTER = -4
local PRESET_FREQUENCIES = { 30, 45, 120, 220, 900, 1300, 2800, 6000, 7500, 11000 }
local MOST_GAIN = 12.7 -- some presets ask for more, and QCY's app cuts them here

local PRESETS: { Preset } = {
  {
    name = DEFAULT,
    index = 1,
    gains = { 0, -3, -7, -13, 2, -5, 3, 2, -15, -4 },
    qualities = { 0.7, 0.7, 1, 0.7, 1.5, 2, 1.8, 2, 3, 2.5 },
  },
  {
    name = "pop",
    index = 2,
    gains = { 0, -8, -9, -15, 2, -5, 3, 2, -12, -2 },
    qualities = { 0.5, 0.5, 1, 0.7, 1.5, 2, 1.8, 1, 3, 2.5 },
  },
  {
    name = "bass",
    index = 3,
    gains = { 0, 3, -5, -10, 2, -7, 0, -2, -15, -6 },
    qualities = { 0.8, 0.7, 1, 0.7, 1.5, 1.5, 1.8, 0.7, 3, 1.5 },
  },
  {
    name = "rock",
    index = 4,
    gains = { 0, 2, -5, -12, -3, -7, 5, 2, -10, -2 },
    qualities = { 0.7, 0.7, 1, 0.7, 0.5, 1.8, 1, 1, 3, 2.5 },
  },
  {
    name = "soft",
    index = 5,
    gains = { 0, -5, -7, -15, 2, -5, 3, 1, -15, -4 },
    qualities = { 0.7, 0.5, 1, 0.5, 1.5, 2, 1.8, 2, 2, 2 },
  },
  {
    name = "classical",
    index = 6,
    gains = { 0, 1, -3, -8, 2, -5, 3, 2, -15, -4 },
    qualities = { 0.7, 0.7, 1, 0.7, 1, 2, 1.8, 2, 3, 2.5 },
  },
  { -- also turns the spatial sound on, so it is not among the presets of the panel
    name = SPATIAL,
    index = 10,
    gains = { 0, -3, -7, -13, 2, -5, 3, 2, -15, -4 },
    qualities = { 0.7, 0.7, 1, 0.7, 1.5, 2, 1.8, 2, 3, 2.5 },
  },
}

-- The button and how it is pressed.
local SLOTS: { [string]: string } = {
  minus_tap = "\3\1",
  plus_tap = "\5\1",
  minus_hold = "\3\5",
  plus_hold = "\5\5",
  multi_tap = "\7\1",
  multi_double = "\7\2",
  multi_triple = "\7\3",
  multi_quadruple = "\7\4",
  multi_hold = "\7\5",
}

local SCENES: { [string]: number } = { adaptive = 5, noise = 1, travel = 2, indoor = 3, wind = 4 }
local MODES: { [string]: string } = { anc = "\1\5\0", off = "\2\0\0", transparency = "\3\1\4" }
local LANGUAGES: { [string]: string } = { en = "JL00", zh = "JL01" }

local FEATURES: headset.Features = {
  scenes = { adaptive = 0, noise = 3, travel = 3, indoor = 3, wind = 0 },
  equalizer = {
    limit = LIMIT,
    frequencies = FREQUENCIES,
    presets = { DEFAULT, "pop", "bass", "rock", "soft", "classical" },
  },
  keys = {
    "minus_tap",
    "plus_tap",
    "minus_hold",
    "plus_hold",
    "multi_tap",
    "multi_double",
    "multi_triple",
    "multi_quadruple",
    "multi_hold",
  },
  functions = { "none", "play", "previous", "next", "volume_up", "volume_down", "noise", "game", "assistant" },
  languages = { "en", "zh" },
  prompt_volumes = { 3, 5, 8 },
  idle_power_off = { 0, 5, 10, 30, 60 },
  timer_limit = LONGEST_TIMER,
}

local M = {
  NAME = "QCY H3 Pro",
  FEATURES = FEATURES,
  -- What is read one by one, since the native commands leave it out.
  RECORDS = {
    record.NOISE,
    record.EQUALIZER,
    record.LDAC,
    record.TWO_DEVICES,
    record.SPATIAL,
    record.PROMPT_VOLUME,
    record.IDLE_POWER_OFF,
    record.TIMER,
    record.LANGUAGE,
  },
}

local function nameOf<V>(names: { [string]: V }, value: V): string?
  for name, known in names do
    if known == value then
      return name
    end
  end

  return nil
end

-- The firmware, or nil when this is another model with the same name.
function M.greeted(answer: string): string?
  local firmware, isKnown = "", false

  for _, found in record.decodeNative(answer) do
    if found.id == PRODUCT then
      isKnown = string.sub(found.value, 1, #MAKER) == MAKER
    elseif found.id == FIRMWARE then
      local digits = string.gsub(found.value, ".", function(octet)
        return string.format("%02x", string.byte(octet))
      end)
      firmware = table.concat(string.split(digits, ""), ".")
    end
  end

  return if isKnown then firmware else nil
end

local function keysOf(value: string): { [string]: string? }
  local keys: { [string]: string? } = {}

  for at = 1, #value - 2, 3 do
    local slot = nameOf(SLOTS, string.sub(value, at, at + 1))
    local code = string.byte(value, at + 2)

    if slot then
      keys[slot] = headset.functionName(if code == NO_FUNCTION then 0 else code)
    end
  end

  return keys
end

function M.takeNative(state: State, answer: string)
  for _, found in record.decodeNative(answer) do
    local first = string.byte(found.value)

    if first == nil then
      continue
    elseif found.id == BATTERY then
      state.battery = { main = headset.batteryOf(first) }
    elseif found.id == KEYS then
      state.keys = keysOf(found.value)
    elseif found.id == GAME then
      state.game = first == GAME_ON
    elseif found.id == BALANCE then
      state.balance = first
    end
  end
end

local function minutes(value: string, at: number): number
  if #value < at + 1 then
    return 0
  end

  local found = string.unpack("<I2", value, at) :: number

  return if found == NEVER then 0 else found
end

-- nil for bytes that are not a curve.
local function curveOf(value: string): Curve?
  if #value < BANDS_AT - 1 or (#value - BANDS_AT + 1) % BAND ~= 0 then
    return nil
  end

  for _, preset in PRESETS do
    if preset.index == string.byte(value) then
      return { preset = preset.name }
    end
  end

  local gains = table.create(#FREQUENCIES, 0)

  for at = BANDS_AT, #value, BAND do
    local frequency = string.unpack("<I2", value, at) :: number
    local band = table.find(FREQUENCIES, frequency)

    if band then
      gains[band] = (string.unpack("<i2", value, at + 2) :: number) / 100
    end
  end

  return { preset = "custom", gains = gains }
end

local function noiseOf(value: string): headset.Noise?
  if #value < 3 then
    return nil
  end

  local mode, scene, level = string.byte(value, 1, 3)

  for _, name in { "off", "transparency" } :: { headset.Mode } do
    if string.byte(MODES[name]) == mode then
      return { mode = name }
    end
  end

  return { mode = "anc", scene = nameOf(SCENES, scene), level = level }
end

M.noiseOf = noiseOf

local TAKERS: { [number]: (state: State, value: string, first: number) -> () } = {
  [record.NOISE] = function(state, value)
    state.noise = noiseOf(value)
  end,
  [record.EQUALIZER] = function(state, value)
    state.equalizer = curveOf(value) or state.equalizer
  end,
  [record.LDAC] = function(state, _, first)
    state.ldac = first == 1
  end,
  [record.TWO_DEVICES] = function(state, _, first)
    state.two_devices = first == 1
  end,
  [record.SPATIAL] = function(state, _, first)
    state.spatial = first == 1
  end,
  [record.PROMPT_VOLUME] = function(state, _, first)
    state.prompt_volume = first
  end,
  [record.IDLE_POWER_OFF] = function(state, value)
    state.idle_power_off = minutes(value, 1)
  end,
  [record.TIMER] = function(state, value)
    state.timer = { minutes = minutes(value, 1), left = minutes(value, 3) }
  end,
  [record.LANGUAGE] = function(state, value)
    state.language = nameOf(LANGUAGES, value)
  end,
}

function M.take(state: State, data: string)
  for _, found in record.decode(data) do
    local taker = TAKERS[found.id]

    if taker then
      taker(state, found.value, (string.byte(found.value)))
    end
  end
end

-- The id and the value of what goes with the native command.
local NATIVE_ENCODERS: { [string]: (value: any) -> (number, string?) } = {
  game = function(value)
    return GAME, string.char(if value == true then GAME_ON else GAME_OFF)
  end,
  balance = function(value)
    return BALANCE, if value >= 0 and value <= 100 then string.char(value) else nil
  end,
  key = function(value)
    local slot, code = SLOTS[value.slot], headset.functionCode(value["function"])

    return KEYS, if slot and code then slot .. string.char(if code == 0 then NO_FUNCTION else code) else nil
  end,
}

-- nil for what goes in a record instead, or that the headphones would not take.
function M.encodeNative(key: string, value: any): string?
  local encoder = NATIVE_ENCODERS[key]

  if encoder == nil then
    return nil
  end

  local id, content = encoder(value)

  return if content then string.pack("<BB", #content + 1, id) .. content else nil
end

function M.isNative(key: string): boolean
  return NATIVE_ENCODERS[key] ~= nil
end

local function encodeBands(
  index: number,
  master: number,
  frequencies: { number },
  gains: { number },
  qualities: { number },
  kind: number
): string
  local parts = { string.pack("<Bi2", index, filter.hundredths(master)) }

  for i, frequency in frequencies do
    local gain = math.clamp(gains[i], -MOST_GAIN, MOST_GAIN)
    local own = if i == 1 and kind == PEAK_KIND then 0 else kind
    table.insert(
      parts,
      string.pack("<I2i2I2B", frequency, filter.hundredths(gain), filter.hundredths(qualities[i]), own)
    )
  end

  return table.concat(parts)
end

function M.encodeCurve(curve: Curve): string?
  for _, preset in PRESETS do
    if preset.name == curve.preset then
      return encodeBands(preset.index, PRESET_MASTER, PRESET_FREQUENCIES, preset.gains, preset.qualities, PEAK_KIND)
    end
  end

  local gains = curve.gains

  if gains == nil or #gains ~= #FREQUENCIES then
    return nil
  end

  local bands: { filter.Band } = {}

  for i, gain in gains do
    if math.abs(gain) > LIMIT then
      return nil
    end

    bands[i] = { frequency = FREQUENCIES[i], gain = gain, quality = QUALITIES[i] }
  end

  local highest, where = filter.highest(bands)
  local master = math.min(0, (if where >= TREBLE then 2 * LOUDEST else LOUDEST) - highest - HEADROOM)

  return encodeBands(CUSTOM_INDEX, master, FREQUENCIES, gains, QUALITIES, CUSTOM_KIND)
end

local function encodeNoise(wanted: headset.Noise): string?
  local mode, scene = MODES[wanted.mode], wanted.scene

  if mode == nil or wanted.mode ~= "anc" or scene == nil then
    return mode
  end

  local code, levels, level = SCENES[scene], FEATURES.scenes[scene], wanted.level or 0

  if code == nil or levels == nil or level < 0 or level >= math.max(1, levels) then
    return nil
  end

  return string.char(1, code, level)
end

local function encodeMinutes(value: number): string
  return string.pack("<I2", if value == 0 then NEVER else value)
end

local function isOf(choices: { number }?, value: number): boolean
  return choices ~= nil and table.find(choices, value) ~= nil
end

local function switch(value: any): string
  return if value == true then "\1" else "\0"
end

local ENCODERS: { [string]: (value: any) -> (number, string?) } = {
  noise = function(value)
    return record.NOISE, encodeNoise(value)
  end,
  equalizer = function(value)
    return record.EQUALIZER, if value.preset == SPATIAL then nil else M.encodeCurve(value)
  end,
  spatial = function(value)
    return record.EQUALIZER, M.encodeCurve({ preset = if value == true then SPATIAL else DEFAULT })
  end,
  ldac = function(value)
    return record.LDAC, switch(value)
  end,
  two_devices = function(value)
    return record.TWO_DEVICES, switch(value)
  end,
  prompt_volume = function(value)
    return record.PROMPT_VOLUME, if isOf(FEATURES.prompt_volumes, value) then string.char(value, 0) else nil
  end,
  idle_power_off = function(value)
    return record.IDLE_POWER_OFF, if isOf(FEATURES.idle_power_off, value) then encodeMinutes(value) else nil
  end,
  timer = function(value)
    local isPossible = value >= 0 and value <= LONGEST_TIMER

    return record.TIMER, if isPossible then encodeMinutes(value) .. "\0\0" else nil
  end,
  language = function(value)
    return record.LANGUAGE, LANGUAGES[value]
  end,
}

-- The record to send, or nil for what the headphones would not take.
function M.encode(key: string, value: any): record.Record?
  local encoder = ENCODERS[key]

  if encoder == nil then
    return nil
  end

  local id, content = encoder(value)

  return if content then { id = id, value = content } else nil
end

-- The settings that make the headphones restart. The equalizer does while it turns the spatial sound off.
function M.restarts(state: State): { string }
  local found = { "ldac", "two_devices", "spatial" }

  if state.spatial then
    table.insert(found, "equalizer")
  end

  return found
end

return table.freeze(M)
