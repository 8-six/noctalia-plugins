--!strict
-- Every choice about appearance: read from the plugin's settings once, checked, and passed down to
-- whatever draws. A card can replace the choices about its own chart.

local tokens = require("./tokens.luau")

export type Meter = "blocks" | "bars" | "ticks"
export type Chart = "line" | "columns"

export type Look = {
  layout: "summary" | "grid" | "compact",
  meter: Meter,
  chart: Chart,
  colors: "resources" | "single" | "neutral",

  hasOutline: boolean,
  outlineWidth: number, -- 0 follows the panel's own outline
  outlineColor: string, -- PANEL_OUTLINE follows the panel's own outline
  background: "filled" | "soft" | "clear",
  corner: number,
  gap: number,
  padding: number,
  hasAge: boolean,
  cardActions: "hover" | "always",
  cardOpen: "double" | "single" | "none",
  textScale: number,
  isAnimated: boolean,

  panelHeight: "fit" | "content" | "fixed",
  maxHeight: number,
  rowHeight: number,
  fillsRows: boolean,

  palette: "theme" | "cool" | "warm" | "mono" | "single" | "neutral", -- the last two come from `colors`
  lineWidth: number,
  lineStyle: "smooth" | "linear" | "step",
  fill: "none" | "single" | "all",
  fillOpacity: number,
  hasGrid: boolean,
  hasAxis: boolean,
  hasThresholds: boolean,
  hasPoints: boolean,
  legend: "top" | "bottom" | "hidden",
  legendRows: number,
  legendValue: "last" | "min" | "max" | "none",
  tooltip: "all" | "single" | "none",
  isCrosshairShared: boolean,
  chartClick: "inspect" | "open",
  columnRadius: number,
  hasColumnValues: boolean,
  pie: "donut" | "bar",
  gauge: "level" | "arc" | "ring",
  hasSpark: boolean,
  hasDelta: boolean,
}

type Rule = {
  key: string, -- in plugin.toml
  default: any,
  token: number?, -- what a negative value stands for
  low: number?,
  high: number?,
  options: { string }?,
}

-- The host wants a color as the default of a color setting, so the shell's own one means "as the panel".
local PANEL_OUTLINE = "outline_variant"
local FOLLOW = -1 -- the shell's own size

local RULES: { [string]: Rule? } = {
  layout = { key = "layout", default = "summary", options = { "summary", "grid", "compact" } },
  meter = { key = "meter", default = "blocks", options = { "blocks", "bars", "ticks" } },
  chart = { key = "chart", default = "line", options = { "line", "columns" } },
  colors = { key = "colors", default = "resources", options = { "resources", "single", "neutral" } },

  hasOutline = { key = "card_outline", default = true },
  outlineWidth = { key = "card_outline_width", default = 0, low = 0, high = 6 },
  outlineColor = { key = "card_outline_color", default = PANEL_OUTLINE },
  background = { key = "card_background", default = "filled", options = { "filled", "soft", "clear" } },
  corner = { key = "card_radius", default = FOLLOW, token = tokens.RADIUS.xl, low = 0, high = 40 },
  gap = { key = "card_gap", default = FOLLOW, token = tokens.CARD_GAP, low = 0, high = 40 },
  padding = { key = "card_padding", default = FOLLOW, token = tokens.CARD_PADDING, low = 4, high = 32 },
  hasAge = { key = "show_card_age", default = false },
  cardActions = { key = "card_actions", default = "hover", options = { "hover", "always" } },
  cardOpen = { key = "card_open", default = "double", options = { "double", "single", "none" } },
  textScale = { key = "text_scale", default = 1, low = 0.85, high = 1.2 },
  isAnimated = { key = "animations", default = true },

  panelHeight = { key = "panel_height", default = "fit", options = { "fit", "content", "fixed" } },
  maxHeight = { key = "panel_max_height", default = 860, low = 400, high = 4000 },
  rowHeight = { key = "row_height", default = 184, low = 90, high = 600 },
  fillsRows = { key = "fill_rows", default = true },

  palette = { key = "palette", default = "theme", options = { "theme", "cool", "warm", "mono" } },
  lineWidth = { key = "line_width", default = 2, low = 1, high = 5 },
  lineStyle = { key = "line_style", default = "smooth", options = { "smooth", "linear", "step" } },
  fill = { key = "line_fill", default = "single", options = { "none", "single", "all" } },
  fillOpacity = { key = "fill_opacity", default = 0.16, low = 0, high = 0.8 },
  hasGrid = { key = "show_grid", default = true },
  hasAxis = { key = "show_axis", default = true },
  hasThresholds = { key = "show_thresholds", default = true },
  hasPoints = { key = "show_points", default = false },
  legend = { key = "legend", default = "bottom", options = { "top", "bottom", "hidden" } },
  legendRows = { key = "legend_rows", default = 2, low = 1, high = 6 },
  legendValue = { key = "legend_value", default = "last", options = { "last", "min", "max", "none" } },
  tooltip = { key = "tooltip", default = "all", options = { "all", "single", "none" } },
  isCrosshairShared = { key = "shared_crosshair", default = true },
  chartClick = { key = "chart_click", default = "inspect", options = { "inspect", "open" } },
  columnRadius = { key = "column_radius", default = FOLLOW, token = tokens.RADIUS.sm, low = 0, high = 12 },
  hasColumnValues = { key = "show_column_values", default = true },
  pie = { key = "pie_style", default = "donut", options = { "donut", "bar" } },
  gauge = { key = "gauge_style", default = "level", options = { "level", "arc", "ring" } },
  hasSpark = { key = "show_sparkline", default = true },
  hasDelta = { key = "show_change", default = true },
}

local M = {
  PANEL_OUTLINE = PANEL_OUTLINE,
  -- What a card may choose for itself, in the order its form shows.
  CARD_FIELDS = table.freeze({ "lineStyle", "fill", "legend", "legendValue", "pie", "gauge" }),
}

local merged: { [Look]: { [any]: Look } } = setmetatable({}, { __mode = "k" }) :: any
local large: { [Look]: Look } = setmetatable({}, { __mode = "k" }) :: any

local function check(rule: Rule, value: any): any
  if type(value) ~= type(rule.default) then
    value = rule.default
  end

  if rule.token and value < 0 then
    return rule.token
  end

  if rule.options then
    return if table.find(rule.options, value) then value else rule.default
  end

  return if rule.low and rule.high then math.clamp(value, rule.low, rule.high) else value
end

-- `get` answers the value of a setting by its key; anything unusable becomes the default.
function M.from(get: (key: string) -> any): Look
  local look: any = {}

  for field, rule in RULES do
    look[field] = check(rule, get(rule.key))
  end

  if look.colors ~= "resources" then
    look.palette = look.colors
  end

  return look
end

function M.read(): Look
  return M.from(noctalia.getConfig)
end

local function ruleOf(field: string): Rule
  return assert(RULES[field], "a field of Look")
end

-- The key of a field in plugin.toml, which its translations use too.
function M.key(field: string): string
  return ruleOf(field).key
end

function M.options(field: string): { string }
  return ruleOf(field).options or {}
end

-- The look of one card. The same inputs give the same table, so drawings can be cached by it.
function M.forCard(look: Look, own: { [string]: any }?): Look
  if own == nil or next(own) == nil then
    return look
  end

  local known = merged[look]

  if known == nil then
    known = setmetatable({}, { __mode = "k" }) :: any
    merged[look] = known
  end

  if known[own] == nil then
    local result: any = table.clone(look)

    for _, field in M.CARD_FIELDS do
      local value = own[field]

      if table.find(M.options(field), value) then
        result[field] = value
      end
    end

    known[own] = result
  end

  return known[own]
end

-- The same look with the room of a whole panel.
function M.detailed(look: Look): Look
  if large[look] == nil then
    local copy = table.clone(look)
    copy.legendRows = ruleOf("legendRows").high or look.legendRows
    large[look] = copy
  end

  return large[look]
end

return table.freeze(M)
