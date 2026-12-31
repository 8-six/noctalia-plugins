--!strict
-- The notifications of what passes a limit. The ones told are kept in a file, so that a full disk is not news at every
-- start of the shell.

local client = require("../lib/client.luau")
local format = require("../lib/format.luau")
local log = require("../lib/log.luau")
local sample = require("../lib/sample.luau")
local storage = require("../shared/storage.luau")
local warning = require("../lib/warning.luau")

local FILE = "warnings.json"
local PERCENT = 100
local HANDLER = "onWarning" -- in the entry of the service
local OPEN = "open"

-- `saved` is what the file has.
export type Warnings = { state: warning.State, saved: string }

local M = {}

-- The same text for the same ids, in any order.
local function signature(told: { [string]: boolean? }): string
  local ids: { string } = {}

  for id in told do
    table.insert(ids, id)
  end

  table.sort(ids)

  return table.concat(ids, "\n")
end

function M.new(): Warnings
  local raw: any = storage.read(FILE)
  local told: { [string]: boolean? } = {}

  for _, id in if type(raw) == "table" and type(raw.told) == "table" then raw.told else {} do
    told[tostring(id)] = true
  end

  return { state = warning.new(told), saved = signature(told) }
end

local function save(self: Warnings)
  local wanted = signature(self.state.told)

  if wanted == self.saved then
    return
  end

  self.saved = wanted
  local isSaved, err = storage.write(FILE, { told = if wanted == "" then {} else string.split(wanted, "\n") })

  if not isSaved then
    log.warn(`cannot save the warnings: {err}`)
  end
end

-- 0 turns a warning off.
local function limit(key: string, unit: number): number?
  local value = tonumber(noctalia.getConfig(key)) or 0
  return if value > 0 then value / unit else nil
end

local function words(found: warning.Warning): (string, string)
  if found.kind == "disk" then
    local share, free = format.percent(found.value), format.bytes(found.freeBytes or 0)
    return noctalia.tr("warn.disk", { path = found.path or "" }),
      noctalia.tr("warn.disk_detail", {
        share = share,
        free = free,
      })
  elseif found.kind == "memory" then
    return noctalia.tr("warn.memory"), noctalia.tr("warn.memory_detail", { share = format.percent(found.value) })
  end

  return noctalia.tr(`warn.{found.kind}`), format.degrees(found.value)
end

local function tell(found: warning.Warning)
  local title, detail = words(found)
  local label = noctalia.tr("list.details")
  noctalia.notifyError(title, detail, {
    actions = { { id = "default", label = label }, { id = OPEN, label = label } },
    onAction = HANDLER,
    context = if found.kind == "disk" then "disks" else found.kind,
  })
end

function M.check(self: Warnings, current: sample.Sample)
  local limits: warning.Limits = {
    disk = limit("warn_disk", PERCENT),
    memory = limit("warn_memory", PERCENT),
    celsius = limit("warn_celsius", 1),
  }

  for _, found in warning.check(self.state, current, limits, noctalia.nowMs()) do
    tell(found)
  end

  save(self)
end

-- A click on a notification. `card` is its context.
function M.open(card: string)
  client.show({ card = card })
end

return table.freeze(M)
