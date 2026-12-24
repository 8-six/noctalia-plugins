--!strict
-- Imported cards against their panel in Grafana: what to keep, what changed, what we can show.

local dashboard = require("./dashboard.luau")
local timerange = require("./timerange.luau")
local types = require("./types.luau")
local util = require("./util.luau")

type Spec = types.Spec
type Upstream = types.Upstream

local HOUR_MS = 3600000
local DASHBOARD_SOURCE = "-- Dashboard --"
local COMPARED = table.freeze({
  "title",
  "type",
  "unit",
  "decimals",
  "min",
  "max",
  "thresholds",
  "targets",
  "transforms",
  "datasource",
  "reduceCalc",
  "interval",
})

local SHAPE = 2 -- bump when dashboard.normalize reads more

local M = { SHAPE = SHAPE }

-- A panel that reuses another panel's result takes that panel's queries.
local function followDashboardSource(spec: Spec, dashboardJson: any): Spec
  if util.asTable(spec.datasource).uid ~= DASHBOARD_SOURCE then
    return spec
  end

  local id = tonumber(util.asTable(spec.targets[1]).panelId)
  local panel = if id then dashboard.findPanel(dashboardJson, id) else nil

  if panel then
    local other = dashboard.normalize(panel)
    spec.datasource, spec.targets = other.datasource, other.targets
  end

  return spec
end

function M.upstream(dashboardJson: any, panelJson: any, linkVars: { [string]: { string } }?): Upstream
  local spec = followDashboardSource(dashboard.normalize(panelJson), dashboardJson)
  local time = dashboardJson.time

  return {
    shape = SHAPE,
    spec = spec,
    vars = dashboard.usedVariables(spec, dashboard.variables(dashboardJson, linkVars)),
    refresh = util.asText(dashboardJson.refresh),
    time = if type(time) == "table" then { from = time.from, to = time.to } else nil,
  }
end

-- Why a change cannot be applied by itself, or nil when it can.
function M.blocker(old: Upstream, new: Upstream?): string?
  if new == nil then
    return "panel_removed"
  end

  if not new.spec.supported and new.spec.rawType ~= old.spec.rawType then
    return "unsupported_type"
  end

  if new.spec.transformations > old.spec.transformations then
    return "transformations"
  end

  return if #new.spec.targets == 0 then "no_queries" else nil
end

-- Names of the fields that changed, for the notice.
function M.changes(old: Upstream, new: Upstream): { string }
  local changed: { string } = {}
  local before: any, after: any = old.spec, new.spec

  for _, field in COMPARED do
    if not util.deepEqual(before[field], after[field]) then
      table.insert(changed, field)
    end
  end

  if not util.deepEqual(old.vars, new.vars) then
    table.insert(changed, "vars")
  end

  return changed
end

-- 29d 23h 59m is meant as 30d: use the largest unit the span nearly fills.
local function spanText(spanMs: number): string
  local seconds = spanMs / 1000

  for _, unit in { { size = 86400, slack = 3600, suffix = "d" }, { size = 3600, slack = 60, suffix = "h" } } do
    local rest = seconds % unit.size

    if rest < unit.slack or rest > unit.size - unit.slack then
      return `{math.floor(seconds / unit.size + 0.5)}{unit.suffix}`
    end
  end

  return `{math.floor(seconds / 60 + 0.5)}m`
end

-- A link with a fixed range that ends now becomes relative, so the card moves with time.
function M.relativize(from: string?, to: string?, nowMs: number): (types.Range, boolean)
  local range: types.Range = { from = from, to = to }

  if from == nil or to == nil or timerange.isRelative(from, to) then
    return range, false
  end

  local fromMs, toMs = timerange.resolve(from, to, nowMs)

  if fromMs == nil or toMs == nil or math.abs(nowMs - toMs) > HOUR_MS then
    return range, false
  end

  return { from = `now-{spanText(toMs - fromMs)}`, to = "now" }, true
end

return table.freeze(M)
