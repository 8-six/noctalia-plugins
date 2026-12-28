--!strict
-- Dashboard JSON to panels and variables in a small stable shape. That shape is what a card keeps
-- as its "upstream", so only fields that change the card are copied.

local transform = require("./transform.luau")
local types = require("./types.luau")
local util = require("./util.luau")

type Spec = types.Spec
type Var = types.Var

export type PanelEntry = { id: number, title: string, type: string, isSupported: boolean }

local asTable, asText = util.asTable, util.asText

local PANEL_TYPES: { [string]: types.ChartKind? } = {
  timeseries = "timeseries",
  graph = "timeseries",
  trend = "timeseries",
  ["state-timeline"] = "timeseries",
  stat = "stat",
  singlestat = "stat",
  gauge = "gauge",
  bargauge = "bargauge",
  barchart = "barchart",
  piechart = "piechart",
  table = "table",
  ["table-old"] = "table",
  text = "text",
}
local OVERRIDE_MATCHERS: { [string]: boolean } = { byName = true, byFrameRefID = true }

local M = {}

-- Every panel, including the ones inside collapsed rows.
local function flatten(dashboard: any): { any }
  local panels = {}

  local function walk(list: any)
    for _, panel in asTable(list) do
      if type(panel) ~= "table" then
        continue
      end

      if panel.type == "row" then
        walk(panel.panels)
      else
        table.insert(panels, panel)
      end
    end
  end

  walk(asTable(dashboard).panels)

  return panels
end

function M.findPanel(dashboard: any, id: number): any?
  for _, panel in flatten(dashboard) do
    if tonumber(panel.id) == id then
      return panel
    end
  end

  return nil
end

-- How a card draws a type of panel, or lines for one it does not know.
function M.chartKind(rawType: string): types.ChartKind
  return PANEL_TYPES[rawType] or "timeseries"
end

local function thresholdSteps(defaults: any): { types.Step }?
  local steps: { types.Step } = {}

  for _, step in asTable(asTable(defaults.thresholds).steps) do
    if type(step) == "table" then
      table.insert(steps, { value = tonumber(step.value), color = asText(step.color) or "green" })
    end
  end

  return if #steps > 0 then steps else nil
end

local function isColored(cellOptions: any): boolean?
  return if string.find(tostring(asTable(cellOptions).type), "^color") then true else nil
end

local function readOverride(properties: any): types.FieldOverride
  local result: types.FieldOverride = {}

  for _, property in asTable(properties) do
    if property.id == "displayName" then
      result.displayName = asText(property.value)
    elseif property.id == "color" then
      result.color = asText(asTable(property.value).fixedColor)
    elseif property.id == "unit" then
      result.unit = asText(property.value)
    elseif property.id == "decimals" then
      result.decimals = tonumber(property.value)
    elseif property.id == "thresholds" then
      result.thresholds = thresholdSteps({ thresholds = property.value })
    elseif property.id == "custom.cellOptions" then
      result.isColored = isColored(property.value)
    elseif property.id == "custom.hidden" then
      result.hidden = property.value == true
    end
  end

  return result
end

-- Several rules may match one field; the later ones win.
local function merge(old: types.FieldOverride?, new: types.FieldOverride): types.FieldOverride
  if old == nil then
    return new
  end

  local merged: any = table.clone(old)

  for key, value in new :: any do
    merged[key] = value
  end

  return merged
end

local function fieldOverrides(fieldConfig: any): { [string]: types.FieldOverride? }
  local overrides: { [string]: types.FieldOverride? } = {}

  for _, entry in asTable(fieldConfig.overrides) do
    local matcher = asTable(asTable(entry).matcher)
    local target = asText(matcher.options)

    if target and OVERRIDE_MATCHERS[matcher.id] then
      local override = readOverride(entry.properties)

      if next(override :: any) ~= nil then
        overrides[target] = merge(overrides[target], override)
      end
    end
  end

  return overrides
end

local function visibleTargets(panel: any): { any }
  local targets = {}

  for _, target in asTable(panel.targets) do
    if type(target) == "table" and target.hide ~= true then
      table.insert(targets, util.deepCopy(target))
    end
  end

  return targets
end

-- Older panels keep the unit in `format` or in the first Y axis.
local function panelUnit(panel: any, defaults: any): string?
  return asText(defaults.unit) or asText(panel.format) or asText(asTable(asTable(panel.yaxes)[1]).format)
end

-- Bars in a time series panel are a column chart.
local function panelKind(rawType: string, custom: any): types.ChartKind
  local kind = M.chartKind(rawType)
  return if kind == "timeseries" and custom.drawStyle == "bars" then "barchart" else kind
end

local function readTransforms(panel: any): ({ types.Transform }?, number)
  local supported: { types.Transform } = {}
  local others = 0

  for _, entry in asTable(panel.transformations) do
    if entry.disabled then
      continue
    end

    if transform.isSupported(entry.id) then
      table.insert(supported, { id = entry.id, options = util.deepCopy(asTable(entry.options)) })
    else
      others += 1
    end
  end

  return if #supported > 0 then supported else nil, others
end

function M.normalize(panel: any): Spec
  local fieldConfig = asTable(panel.fieldConfig)
  local defaults = asTable(fieldConfig.defaults)
  local options = asTable(panel.options)
  local custom = asTable(defaults.custom)
  local stacking = options.stacking or asTable(custom.stacking).mode
  local transforms, others = readTransforms(panel)
  local rawType = asText(panel.type) or "timeseries"

  return {
    panelId = tonumber(panel.id) or 0,
    type = panelKind(rawType, custom),
    rawType = rawType,
    supported = PANEL_TYPES[rawType] ~= nil,
    title = asText(panel.title) or "",
    description = asText(panel.description),
    datasource = util.deepCopy(panel.datasource),
    targets = visibleTargets(panel),
    unit = panelUnit(panel, defaults),
    decimals = tonumber(defaults.decimals),
    min = tonumber(defaults.min),
    max = tonumber(defaults.max),
    thresholds = thresholdSteps(defaults),
    reduceCalc = asText(asTable(asTable(options.reduceOptions).calcs)[1]),
    interval = asText(panel.interval),
    maxDataPoints = tonumber(panel.maxDataPoints),
    timeFrom = asText(panel.timeFrom),
    timeShift = asText(panel.timeShift),
    transforms = transforms,
    transformations = others,
    isStacked = if stacking == "normal" or stacking == "percent" then true else nil,
    xField = asText(options.xField),
    areRows = if asTable(options.reduceOptions).values == true then true else nil,
    isColored = isColored(custom.cellOptions),
    libraryPanelUid = asText(asTable(panel.libraryPanel).uid),
    content = if rawType == "text" then asText(options.content) else nil,
    overrides = fieldOverrides(fieldConfig),
  }
end

-- A library panel keeps its model elsewhere; the dashboard has only its id, position and title.
function M.mergeLibrary(panel: any, model: any): any
  local merged = util.deepCopy(model)
  merged.id = panel.id
  merged.gridPos = panel.gridPos
  merged.title = asText(panel.title) or merged.title

  return merged
end

local function currentValues(raw: any): { string }
  local value = asTable(raw.current).value
  local values = {}

  if type(value) == "table" then
    for _, item in value do
      table.insert(values, tostring(item))
    end
  elseif value ~= nil then
    values[1] = tostring(value)
  end

  local isFixed = raw.type == "constant" or raw.type == "textbox"

  return if #values == 0 and isFixed and type(raw.query) == "string" then { raw.query } else values
end

-- "a,b,c" or "Text : value, ...".
local function customOptions(query: any): { string }
  local options = {}

  for _, part in util.split(asText(query) or "", ",") do
    local item = util.trim(part)
    local value = string.gsub(string.match(item, "^.-%s+:%s+(.+)$") or item, "\\,", ",")

    if value ~= "" then
      table.insert(options, value)
    end
  end

  return options
end

local function savedOptions(raw: any): { string }
  local options = {}

  for _, option in asTable(raw.options) do
    local value = asTable(option).value

    if value ~= nil and value ~= "$__all" then
      table.insert(options, tostring(value))
    end
  end

  return if #options == 0 and raw.type == "custom" then customOptions(raw.query) else options
end

-- The dashboard's variables, with the values of the link on top.
function M.variables(dashboard: any, linkVars: { [string]: { string }? }?): { Var }
  local vars: { Var } = {}

  for _, raw in asTable(asTable(asTable(dashboard).templating).list) do
    if type(raw) ~= "table" or type(raw.name) ~= "string" then
      continue
    end

    local fromLink = if linkVars then linkVars[raw.name] else nil
    table.insert(vars, {
      name = raw.name,
      type = tostring(raw.type or "custom"),
      values = if fromLink then table.clone(fromLink) else currentValues(raw),
      options = savedOptions(raw),
      allValue = asText(raw.allValue),
      multi = raw.multi == true,
      includeAll = raw.includeAll == true,
      label = asText(raw.label),
      hide = tonumber(raw.hide),
    })
  end

  return vars
end

-- The names after each `opening`. A plain search is many times faster than a pattern over long queries.
local function mention(text: string, opening: string, pattern: string, mentioned: { [string]: boolean })
  local at = string.find(text, opening, 1, true)

  while at do
    local name = string.match(text, pattern, at + #opening)

    if name then
      mentioned[name] = true
    end

    at = string.find(text, opening, at + #opening, true)
  end
end

-- Only the variables this panel mentions.
function M.usedVariables(spec: Spec, vars: { Var }): { Var }
  local text = noctalia.json.encode({ spec.targets, spec.datasource or "", spec.title }) or ""
  local mentioned: { [string]: boolean } = {}
  mention(text, "$", "^%{?([%w_]+)", mentioned)
  mention(text, "[[", "^([%w_]+)", mentioned)

  local used = {}

  for _, var in vars do
    if mentioned[var.name] then
      table.insert(used, var)
    end
  end

  return used
end

-- The short list for the panel picker.
function M.panelList(dashboard: any): { PanelEntry }
  local entries: { PanelEntry } = {}

  for _, panel in flatten(dashboard) do
    local rawType = tostring(panel.type or "")
    table.insert(entries, {
      id = tonumber(panel.id) or 0,
      title = asText(panel.title) or `#{panel.id}`,
      type = PANEL_TYPES[rawType] or rawType,
      isSupported = PANEL_TYPES[rawType] ~= nil or panel.libraryPanel ~= nil,
    })
  end

  return entries
end

return table.freeze(M)
