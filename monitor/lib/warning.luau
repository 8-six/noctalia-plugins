--!strict
-- When something passes a limit of the settings, and when that is worth telling.

local memory = require("./memory.luau")
local sample = require("./sample.luau")

export type Kind = "disk" | "memory" | "processor" | "graphics"
-- A share from 0 to 1, or degrees. nil never warns.
export type Limits = { disk: number?, memory: number?, celsius: number? }
export type Warning = {
  id: string,
  kind: Kind,
  value: number,
  path: string?, -- of a disk
  freeBytes: number?, -- of a disk
}
-- By id: since when each one is past its limit, and the ones already told.
export type State = { since: { [string]: number? }, told: { [string]: boolean? } }
type Reading = { warning: Warning, limit: number, margin: number, holdMs: number }

local SHARE_MARGIN, CELSIUS_MARGIN = 0.03, 5 -- under the limit, before it can be told again
local HOLD_MS = 60000 -- a peak of memory or of heat is not news

local M = {}

function M.new(told: { [string]: boolean? }?): State
  return { since = {}, told = told or {} }
end

local function addDisks(list: { Reading }, mounts: { sample.Mount }, limit: number)
  local seen: { [string]: boolean? } = {}

  for _, mount in mounts do
    -- Two folders of one volume, as in Btrfs, are full together.
    local volume = `{mount.usedBytes}:{mount.totalBytes}`

    if not seen[volume] then
      seen[volume] = true
      local value = memory.share(mount.usedBytes, mount.totalBytes)
      local free = mount.totalBytes - mount.usedBytes
      local found: Warning =
        { id = `disk:{mount.path}`, kind = "disk", value = value, path = mount.path, freeBytes = free }
      table.insert(list, {
        warning = found,
        limit = limit,
        margin = SHARE_MARGIN,
        holdMs = 0,
      })
    end
  end
end

local function addCelsius(list: { Reading }, kind: Kind, celsius: number?, limit: number)
  if celsius then
    table.insert(list, {
      warning = { id = kind, kind = kind, value = celsius },
      limit = limit,
      margin = CELSIUS_MARGIN,
      holdMs = HOLD_MS,
    })
  end
end

local function readings(current: sample.Sample, limits: Limits): { Reading }
  local list: { Reading } = {}

  if limits.disk then
    addDisks(list, current.disks.mounts, limits.disk)
  end

  if limits.memory then
    local value = memory.share(current.memory.usedBytes, current.memory.totalBytes)
    local found: Warning = { id = "memory", kind = "memory", value = value }
    table.insert(list, {
      warning = found,
      limit = limits.memory,
      margin = SHARE_MARGIN,
      holdMs = HOLD_MS,
    })
  end

  if limits.celsius then
    addCelsius(list, "processor", current.processor.celsius, limits.celsius)
    addCelsius(list, "graphics", if current.graphics then current.graphics.celsius else nil, limits.celsius)
  end

  return list
end

-- What to tell now. Each one is told once, until it goes back well under its limit.
function M.check(state: State, current: sample.Sample, limits: Limits, nowMs: number): { Warning }
  local news: { Warning } = {}

  for _, reading in readings(current, limits) do
    local id, value = reading.warning.id, reading.warning.value

    if value < reading.limit then
      state.since[id] = nil
      state.told[id] = if value < reading.limit - reading.margin then nil else state.told[id]
      continue
    end

    local since = state.since[id] or nowMs
    state.since[id] = since

    if not state.told[id] and nowMs - since >= reading.holdMs then
      state.told[id] = true
      table.insert(news, reading.warning)
    end
  end

  return news
end

return table.freeze(M)
