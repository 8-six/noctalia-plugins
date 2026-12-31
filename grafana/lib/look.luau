--!strict
-- The choices about appearance: read from the plugin's settings once, checked, and passed down to whatever draws. A card
-- can replace the choices about its own chart.

export type Chart = "line" | "columns"
export type Colors = "resources" | "single" | "neutral"

export type Look = {
  layout: "summary" | "grid" | "compact",
  chart: Chart,
  colors: Colors,
  cardOpen: "double" | "single" | "none",
  panelHeight: "fit" | "content" | "fixed",

  lineStyle: "smooth" | "linear" | "step",
  fill: "none" | "single" | "all",
  legend: "top" | "bottom" | "hidden",
  legendRows: number,
  tooltip: "all" | "single" | "none",
  chartClick: "inspect" | "open",

  -- Only a card chooses these.
  legendValue: "last" | "min" | "max" | "none",
  pie: "donut" | "bar",
  gauge: "level" | "arc" | "ring",
}

type Rule = {
  key: string, -- in plugin.toml, and in the translations
  options: { string }, -- the first is the default
  isCardOnly: boolean?,
}

local LEGEND_ROWS, LARGE_LEGEND_ROWS = 2, 6

local RULES: { [string]: Rule? } = {
  layout = { key = "layout", options = { "summary", "grid", "compact" } },
  chart = { key = "chart", options = { "line", "columns" } },
  colors = { key = "colors", options = { "resources", "single", "neutral" } },
  cardOpen = { key = "card_open", options = { "single", "double", "none" } },
  panelHeight = { key = "panel_height", options = { "fit", "content", "fixed" } },

  lineStyle = { key = "line_style", options = { "smooth", "linear", "step" } },
  fill = { key = "line_fill", options = { "single", "none", "all" } },
  legend = { key = "legend", options = { "bottom", "top", "hidden" } },
  tooltip = { key = "tooltip", options = { "all", "single", "none" } },
  chartClick = { key = "chart_click", options = { "open", "inspect" } },

  legendValue = { key = "legend_value", options = { "last", "min", "max", "none" }, isCardOnly = true },
  pie = { key = "pie_style", options = { "donut", "bar" }, isCardOnly = true },
  gauge = { key = "gauge_style", options = { "level", "arc", "ring" }, isCardOnly = true },
}

-- What a card may choose for itself.
local CARD_FIELDS = table.freeze({ "lineStyle", "fill", "legend", "legendValue", "pie", "gauge" })

local M = {}

local merged: { [Look]: { [any]: Look } } = setmetatable({}, { __mode = "k" }) :: any
local large: { [Look]: Look } = setmetatable({}, { __mode = "k" }) :: any

-- `get` answers the value of a setting by its key; anything unusable becomes the default.
function M.from(get: (key: string) -> any): Look
  local look: any = { legendRows = LEGEND_ROWS }

  for field, rule in RULES do
    local value = if rule.isCardOnly then nil else get(rule.key)
    look[field] = if table.find(rule.options, value) then value else rule.options[1]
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
  return ruleOf(field).options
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

    for _, field in CARD_FIELDS do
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
    copy.legendRows = LARGE_LEGEND_ROWS
    large[look] = copy
  end

  return large[look]
end

return table.freeze(M)
