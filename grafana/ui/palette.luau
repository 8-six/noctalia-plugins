--!strict
-- Colors at draw time. Series and thresholds keep Grafana's names in the model; here they become
-- theme roles, or Grafana's own colors when the card asks for them.

local thresholds = require("../lib/thresholds.luau")

local HEX = "^#%x%x%x%x%x%x"

-- The theme has no warning role, and its tertiary can be any hue (green in the default theme).
local WARNING_ON_DARK, WARNING_ON_LIGHT = "#F2B457", "#9A6200"

-- Red is left out: in a series it would read as an alarm.
local SERIES_ON_DARK = table.freeze({
  "primary",
  "#4FC3C7",
  "#F0A35E",
  "#B79CF2",
  "#8CC265",
  "#EF8FB5",
  "#6FA8F5",
  "#D8C45A",
})
local SERIES_ON_LIGHT = table.freeze({
  "primary",
  "#00797E",
  "#A85B00",
  "#6A4BC4",
  "#3F7A1D",
  "#B0356E",
  "#1E63C4",
  "#7A6A00",
})
local GRAFANA_SERIES = table.freeze({
  "#73BF69",
  "#F2CC0C",
  "#8AB8FF",
  "#FF780A",
  "#F2495C",
  "#5794F2",
  "#B877D9",
  "#705DA0",
})
local GRAFANA_NAMES: { [string]: string } = {
  green = "#73BF69",
  ["semi-dark-green"] = "#56A64B",
  ["dark-green"] = "#37872D",
  ["light-green"] = "#96D98D",
  red = "#F2495C",
  ["semi-dark-red"] = "#E02F44",
  ["dark-red"] = "#C4162A",
  ["light-red"] = "#FF7383",
  orange = "#FF9830",
  ["semi-dark-orange"] = "#FA6400",
  ["dark-orange"] = "#FA6400",
  ["light-orange"] = "#FFB357",
  yellow = "#FADE2A",
  ["semi-dark-yellow"] = "#F2CC0C",
  ["dark-yellow"] = "#E0B400",
  ["light-yellow"] = "#FFEE52",
  blue = "#5794F2",
  ["semi-dark-blue"] = "#3274D9",
  ["dark-blue"] = "#1F60C4",
  ["light-blue"] = "#8AB8FF",
  purple = "#B877D9",
  ["semi-dark-purple"] = "#A352CC",
  ["dark-purple"] = "#8F3BB8",
  ["light-purple"] = "#CA95E5",
}

local M = {}

function M.warning(): string
  return if noctalia.isDarkMode() then WARNING_ON_DARK else WARNING_ON_LIGHT
end

-- The color of a severity, or `normal` when nothing is wrong.
function M.severity(level: number, normal: string): string
  if level >= thresholds.CRITICAL then
    return "error"
  end

  return if level == thresholds.WARNING then M.warning() else normal
end

local function grafanaColor(name: string): string?
  return GRAFANA_NAMES[string.lower(name)] or string.match(name, HEX)
end

-- A threshold color: by severity in the theme, or Grafana's own.
function M.threshold(name: string?, mode: string, normal: string): string
  if name == nil or name == "text" or name == "transparent" then
    return normal
  end

  if mode == "grafana" then
    return grafanaColor(name) or normal
  end

  return M.severity(thresholds.severityOf(name), normal)
end

function M.series(index: number, name: string?, mode: string): string
  local fixed = if name then grafanaColor(name) else nil

  if fixed then
    return fixed
  end

  local colors = if mode == "grafana"
    then GRAFANA_SERIES
    elseif noctalia.isDarkMode() then SERIES_ON_DARK
    else SERIES_ON_LIGHT

  return colors[(index - 1) % #colors + 1]
end

-- A role or hex with alpha.
function M.alpha(color: string, amount: number): string
  local clamped = math.clamp(amount, 0, 1)

  if string.sub(color, 1, 1) ~= "#" then
    return string.format("%s/%.3f", color, clamped)
  end

  return string.format("%s%02X", string.sub(color, 1, 7), math.floor(clamped * 255 + 0.5))
end

return table.freeze(M)
