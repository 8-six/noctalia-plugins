--!strict
-- What headphonesd writes about each pair of headphones. The names of the fields are the ones of its JSON.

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
  equalizer: { limit: number, frequencies: { number }, presets: { string } },
  keys: { string },
  functions: { string },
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
  error: string?,
  features: Features,
  restarts: { string }, -- the settings that make them restart
  state: State,
}

local M = {}

-- nil for a line that is not a list of headphones.
function M.parse(decoded: any): { Headset }?
  if type(decoded) ~= "table" or type(decoded.headphones) ~= "table" then
    return nil
  end

  -- The program and the plugin come from the same commit, so the rest has the shape of the types.
  local list: { Headset } = decoded.headphones

  for _, headset in list do
    headset.state.battery = headset.state.battery or {}
    headset.state.keys = headset.state.keys or {}
  end

  return list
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
