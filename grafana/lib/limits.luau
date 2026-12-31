--!strict
-- The limits that Grafana sets on a panel, for the cards that tell when a value passes one.

local thresholds = require("./thresholds.luau")
local types = require("./types.luau")

type Step = types.Step
type Limit = types.Limit

export type Reading = { severity: number, name: string, value: number, unit: string? }

local LEVELS: { [Limit]: number } = { warning = thresholds.WARNING, critical = thresholds.CRITICAL }
local ORDER: { Limit } = { "critical", "warning" }

local M = { ORDER = ORDER }

-- Where a level begins. For a value that is bad when low, that is where the step above the bad one begins.
function M.valueOf(steps: { Step }?, limit: Limit): number?
  for i, step in steps or {} do
    if thresholds.severityOf(step.color) == LEVELS[limit] then
      local above = (steps :: { Step })[i + 1]
      return step.value or (if above then above.value else nil)
    end
  end

  return nil
end

-- The limits a card can choose from, the most serious first.
function M.available(steps: { Step }?): { Limit }
  local list: { Limit } = {}

  for _, limit in ORDER do
    if M.valueOf(steps, limit) then
      table.insert(list, limit)
    end
  end

  return list
end

-- The worst of the values a card shows, or nil without any.
function M.worst(model: types.Model): Reading?
  local worst: Reading? = nil

  local function take(name: string, value: number?, unit: string?)
    if value == nil then
      return
    end

    local severity = thresholds.severity(model.thresholds, value)

    if worst == nil or severity > worst.severity then
      worst = { severity = severity, name = name, value = value, unit = unit }
    end
  end

  for _, item in model.items or {} do
    take(item.name, item.value, model.unit)
  end

  for _, series in model.series or {} do
    take(series.name, series.last, series.unit or model.unit)
  end

  return worst
end

function M.isPast(reading: Reading, limit: Limit): boolean
  return reading.severity >= LEVELS[limit]
end

return table.freeze(M)
