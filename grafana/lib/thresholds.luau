--!strict
-- Grafana thresholds: the active step and how serious its color is.

local types = require("./types.luau")

type Step = types.Step

local HEX_WARM_RED = 200 -- a hex color with more red than this counts as warm...
local HEX_WARNING_GREEN = 120 -- ...and with this much green as orange or yellow

local OK, WARNING, CRITICAL = 0, 1, 2

local M = { OK = OK, WARNING = WARNING, CRITICAL = CRITICAL }

-- The last step the value reached. The first one is the base and has no value.
function M.active(steps: { Step }?, value: number?): Step?
  if steps == nil or value == nil then
    return nil
  end

  local found: Step? = steps[1]

  for _, step in steps do
    if step.value and value >= step.value then
      found = step
    end
  end

  return found
end

function M.severityOf(color: string): number
  local name = string.lower(color)

  if string.find(name, "red", 1, true) then
    return CRITICAL
  end

  if string.find(name, "orange", 1, true) or string.find(name, "yellow", 1, true) then
    return WARNING
  end

  local red, green = string.match(name, "^#(%x%x)(%x%x)")

  if red == nil or green == nil or (tonumber(red, 16) :: number) <= HEX_WARM_RED then
    return OK
  end

  return if (tonumber(green, 16) :: number) < HEX_WARNING_GREEN then CRITICAL else WARNING
end

function M.severity(steps: { Step }?, value: number?): number
  local step = M.active(steps, value)
  return if step then M.severityOf(step.color) else OK
end

return table.freeze(M)
