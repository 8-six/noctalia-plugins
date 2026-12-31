--!strict
-- The bytes of the curves are those that a QCY H3 Pro took from QCY's app, as recorded by github.com/jvdutrag/h3p.

local bytes = require("./bytes.luau")
local h3pro = require("../lib/h3pro.luau")
local headset = require("../lib/headset.luau")
local record = require("../lib/record.luau")
local testing = require("../../.tools/testing.luau")

local check = testing.check

-- What a QCY H3 Pro answers to the greeting, and to the command that reads the native settings.
local GREETING = "0200200501000000010902aabbccddeeff8e0107040000000900000305053302060a04080100010409000000050a1c524177"
  .. "110b30313233343536373839414243444546150c6a6c5f73646b5f61633639375f7075626c697368050d0110021c081100aa"
  .. "bbcc11223302120003134200051500000000"
local NATIVE = "04005d00000b015143592048332050726f020a02020c320205015b0203010603020003030003040003050203810603828003"
  .. "838003848003858005010505020005030005040005050305810505828005838005848005858007010107020707037f070400"
  .. "0705000781800782800783800784800785800400640000020402070605d61c524177"

local PRESETS: { [string]: string } = {
  spatial = "0a70fe1e0000004600002d00d4fe460002780044fd640002dc000afb4600028403c8009600"
    .. "0214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002",
  default = "0170fe1e0000004600002d00d4fe460002780044fd640002dc000afb4600028403c8009600"
    .. "0214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002",
  pop = "0270fe1e0000003200002d00e0fc32000278007cfc640002dc000afb4600028403c8009600"
    .. "0214050cfec80002f00a2c01b400027017c8006400024c1d50fb2c0102f82a38fffa0002",
  bass = "0370fe1e0000005000002d002c0146000278000cfe640002dc0018fc4600028403c8009600"
    .. "02140544fd960002f00a0000b40002701738ff4600024c1d0afb2c0102f82aa8fd960002",
  rock = "0470fe1e0000004600002d00c80046000278000cfe640002dc0050fb4600028403d4fe3200"
    .. "02140544fdb40002f00af4016400027017c8006400024c1d18fc2c0102f82a38fffa0002",
  soft = "0570fe1e0000004600002d000cfe320002780044fd640002dc000afb3200028403c8009600"
    .. "0214050cfec80002f00a2c01b4000270176400c800024c1d0afbc80002f82a70fec80002",
  classical = "0670fe1e0000004600002d0064004600027800d4fe640002dc00e0fc4600028403c8006400"
    .. "0214050cfec80002f00a2c01b400027017c800c800024c1d0afb2c0102f82a70fefa0002",
}

local CUSTOM: { { gains: { number }, want: string } } = {
  {
    gains = { 5, 2, 0, 0, 0, 0, 0, 1, 2, 3 },
    want = "ff12ff2000f4012800ff4000c8007800ff7d0000009600fffa0000009600fff40100007800"
      .. "ffe80300005000ffd00700007800ffa00f64007800ff401fc8007800ff803e2c017800ff",
  },
  {
    gains = { 6, 4, 1, 0, 0, 0, 0, 0, 0, 0 },
    want = "fffcfd200058022800ff400090017800ff7d0064009600fffa0000009600fff40100007800"
      .. "ffe80300005000ffd00700007800ffa00f00007800ff401f00007800ff803e00007800ff",
  },
  {
    gains = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    want = "ff0000200000002800ff400000007800ff7d0000009600fffa0000009600fff40100007800"
      .. "ffe80300005000ffd00700007800ffa00f00007800ff401f00007800ff803e00007800ff",
  },
  {
    gains = { 0, 0, 0, 0, 0, 0, 0, 0, 8, 8 },
    want = "ff91ff200000002800ff400000007800ff7d0000009600fffa0000009600fff40100007800"
      .. "ffe80300005000ffd00700007800ffa00f00007800ff401f20037800ff803e20037800ff",
  },
  {
    gains = { -8, -8, -8, -8, -8, -8, -8, -8, -8, -8 },
    want = "ff00002000e0fc2800ff4000e0fc7800ff7d00e0fc9600fffa00e0fc9600fff401e0fc7800"
      .. "ffe803e0fc5000ffd007e0fc7800ffa00fe0fc7800ff401fe0fc7800ff803ee0fc7800ff",
  },
}

local function curveOf(data: string): headset.Curve?
  local state: headset.State = { battery = {}, keys = {} }
  h3pro.take(state, record.encode(record.EQUALIZER, data))

  return state.equalizer
end

for name, want in PRESETS do
  check(`the preset {name}`, bytes.hex(h3pro.encodeCurve({ preset = name }) or ""), want)
  check(`{name} is read back`, curveOf(bytes.of(want)), { preset = name })
end

for i, curve in CUSTOM do
  check(`the curve {i}`, bytes.hex(h3pro.encodeCurve({ preset = "custom", gains = curve.gains }) or ""), curve.want)
  check(`the curve {i} is read back`, curveOf(bytes.of(curve.want)), { preset = "custom", gains = curve.gains })
end

check("the firmware", h3pro.greeted(bytes.of(GREETING)), "0.5.3.3")
check("another product", h3pro.greeted(bytes.of((string.gsub(GREETING, "1c524177", "1c529999")))), nil)

local state: headset.State = { battery = {}, keys = {} }
h3pro.takeNative(state, bytes.of(NATIVE))
check(
  "what the native settings say",
  state,
  {
    battery = { main = { level = 100, charging = false } },
    game = false,
    balance = 50,
    keys = {
      minus_tap = "volume_down",
      plus_tap = "volume_up",
      minus_hold = "previous",
      plus_hold = "next",
      multi_tap = "play",
      multi_double = "game",
      multi_triple = "none",
      multi_quadruple = "none",
      multi_hold = "none",
    },
  } :: any
)

state = { battery = {}, keys = {} } :: headset.State
h3pro.take(state, bytes.of("1703010102" .. "230100" .. "240101" .. "2d0101" .. "1d020508" .. "1f020500"))
h3pro.take(state, bytes.of("1404" .. "1e000c00" .. "1904" .. "4a4c3031"))
check(
  "what the records say",
  state,
  {
    battery = {},
    keys = {},
    noise = { mode = "anc", scene = "noise", level = 2 },
    ldac = false,
    two_devices = true,
    spatial = true,
    prompt_volume = 5,
    idle_power_off = 5,
    timer = { minutes = 30, left = 12 },
    language = "zh",
  } :: any
)
check("an equalizer under the spatial sound", h3pro.restarts(state), { "ldac", "two_devices", "spatial", "equalizer" })

local function sent(key: string, value: any): string?
  local found = h3pro.encode(key, value)

  return if found then bytes.hex(record.encode(found.id, found.value)) else nil
end

check("transparency", sent("noise", { mode = "transparency" }), "1703030104")
check("off", sent("noise", { mode = "off" }), "1703020000")
check("noise cancelling is adaptive", sent("noise", { mode = "anc" }), "1703010500")
check("a scene", sent("noise", { mode = "anc", scene = "indoor", level = 2 }), "1703010302")
check("LDAC", sent("ldac", true), "230101")
check("no timer", sent("timer", 0), "1404ffff0000")
check("a timer", sent("timer", 30), "14041e000000")
check("never idle", sent("idle_power_off", 0), "1f02ffff")
check("the voice", sent("language", "zh"), "19044a4c3031")
check("the game mode", bytes.hex(h3pro.encodeNative("game", true) or ""), "020502")
check("the balance", bytes.hex(h3pro.encodeNative("balance", 40) or ""), "020c28")
check(
  "a button",
  bytes.hex(h3pro.encodeNative("key", { slot = "multi_triple", ["function"] = "none" }) or ""),
  "040207037f"
)

for name, refused in
  {
    ["a long timer"] = { "timer", 721 },
    ["an idle time that it does not have"] = { "idle_power_off", 7 },
    ["a volume that it does not have"] = { "prompt_volume", 4 },
    ["a language"] = { "language", "fr" },
    ["a mode"] = { "noise", { mode = "loud" } },
    ["a level of a scene without any"] = { "noise", { mode = "anc", scene = "wind", level = 1 } },
    ["a gain over the limit"] = { "equalizer", { preset = "custom", gains = { 8.1, 0, 0, 0, 0, 0, 0, 0, 0, 0 } } },
    ["few bands"] = { "equalizer", { preset = "custom", gains = { 1 } } },
    ["an unknown preset"] = { "equalizer", { preset = "jazz" } },
    ["the preset of another setting"] = { "equalizer", { preset = "spatial" } },
    ["a setting of the earbuds"] = { "touch", true },
  } :: { [string]: { any } }
do
  check(`refuses {name}`, h3pro.encode(refused[1], refused[2]), nil)
end

check("refuses a balance", h3pro.encodeNative("balance", 101), nil)
check("refuses a button", h3pro.encodeNative("key", { slot = "left_tap", ["function"] = "play" }), nil)

testing.finish()
