--!strict
-- What is known about a pair of headphones: what the model can do, and what the pair said.

export type Status = "away" | "connecting" | "ready" | "restarting" | "released" | "failed" | "unsupported"
export type Mode = "anc" | "transparency" | "off"

export type Battery = { level: number, charging: boolean }
export type Noise = { mode: Mode, scene: string?, level: number? }
export type Curve = { preset: string, gains: { number }? } -- an empty preset is a curve of another app
export type Timer = { minutes: number, left: number }

-- A setting that is missing is one that the headphones do not have.
export type State = {
  firmware: string?,
  battery: { [string]: Battery? },
  noise: Noise?,
  equalizer: Curve?,
  keys: { [string]: string? },
  game: boolean?,
  ldac: boolean?,
  two_devices: boolean?,
  spatial: boolean?,
  touch: boolean?,
  balance: number?,
  prompt_volume: number?,
  idle_power_off: number?,
  timer: Timer?,
  language: string?,
}

export type Features = {
  scenes: { [string]: number? }, -- the number of levels of each
  equalizer: {
    limit: number,
    frequencies: { number },
    presets: { string },
    curves: { [string]: { number }? }?, -- the gains of the presets, for a model whose presets have the same bands
  },
  keys: { string },
  functions: { string }, -- of a button
  languages: { string }?,
  prompt_volumes: { number }?,
  idle_power_off: { number }?,
  timer_limit: number?,
}

export type Headset = {
  address: string,
  name: string,
  status: Status,
  connected: boolean,
  error: string?, -- a reason of service/link.luau
  features: Features,
  restarts: { string }, -- the settings that make them restart
  state: State,
  refused: string?, -- the setting that they did not take, for a moment
}

local M = {}

local FUNCTIONS: { [string]: number } = {
  none = 0,
  play = 1,
  previous = 2,
  next = 3,
  assistant = 4,
  volume_up = 5,
  volume_down = 6,
  game = 7,
  noise = 11,
}

-- What a button can do, by the number that both models have for it.
function M.functionCode(name: string): number?
  return FUNCTIONS[name]
end

function M.functionName(code: number): string?
  for name, known in FUNCTIONS do
    if known == code then
      return name
    end
  end

  return nil
end

-- The top bit says that it charges. nil for a side that is not there.
function M.batteryOf(encoded: number): Battery?
  local level = bit32.band(encoded, 0x7F)

  return if level > 0 and level <= 100 then { level = level, charging = encoded >= 0x80 } else nil
end

local function covers(wanted: any, found: any): boolean
  if type(wanted) ~= "table" or type(found) ~= "table" then
    return wanted == found
  end

  for name, value in wanted do
    if not covers(value, found[name]) then
      return false
    end
  end

  return true
end

-- Whether the headphones have the value of a setting. What the value leaves open may be anything.
function M.has(state: State, key: string, value: any): boolean
  if key == "key" then
    return state.keys[value.slot] == value["function"]
  elseif key == "timer" then
    return state.timer ~= nil and state.timer.minutes == value
  end

  return covers(value, (state :: any)[key])
end

-- Restarting headphones are gone for a moment, and come back.
function M.isHere(headset: Headset): boolean
  return headset.connected or headset.status == "restarting"
end

function M.here(list: { Headset }): { Headset }
  local found: { Headset } = {}

  for _, headset in list do
    if M.isHere(headset) then
      table.insert(found, headset)
    end
  end

  return found
end

-- The pair in use: the wanted one, or else one whose controls answer. nil when none is here.
function M.pick(list: { Headset }, wanted: string?): Headset?
  local here = M.here(list)
  local best = here[1]

  for _, headset in here do
    if headset.address == wanted then
      return headset
    end

    if headset.status == "ready" and best.status ~= "ready" then
      best = headset
    end
  end

  return best
end

function M.needsRestart(headset: Headset, key: string): boolean
  return table.find(headset.restarts, key) ~= nil
end

-- "QCY H3 Pro" is the "H3 Pro" of "QCY".
function M.brandAndModel(name: string): (string, string)
  local brand, model = string.match(name, "^(%S+)%s+(.+)$")

  return brand or "", model or name
end

return table.freeze(M)
