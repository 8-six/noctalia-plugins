--!strict
-- Colors at draw time. Series and thresholds keep Grafana's names in the model; here they become
-- theme roles, or Grafana's own colors when the card asks for them.

local thresholds = require("../lib/thresholds.luau")

type Pair = { dark: { string }, light: { string } }

local HEX = "^#%x%x%x%x%x%x"

-- The theme has no warning role, and its tertiary can be any hue (green in the default theme).
local WARNING_ON_DARK, WARNING_ON_LIGHT = "#F2B457", "#9A6200"

-- The roles come from the theme, in the order the Monitor plugin uses them. Red is left out: in a series it would read as an alarm.
local PALETTES: { [string]: Pair? } = {
  theme = {
    dark = {
      "primary",
      "tertiary",
      "secondary",
      "#4FC3C7",
      "#F0A35E",
      "#B79CF2",
      "#8CC265",
      "#EF8FB5",
      "#6FA8F5",
      "#D8C45A",
    },
    light = {
      "primary",
      "tertiary",
      "secondary",
      "#00797E",
      "#A85B00",
      "#6A4BC4",
      "#3F7A1D",
      "#B0356E",
      "#1E63C4",
      "#7A6A00",
    },
  },
  cool = {
    dark = { "#6FA8F5", "#4FC3C7", "#B79CF2", "#7FD6A4", "#8FB8D8", "#9A8CF0", "#5FD0E6", "#A9C7A0" },
    light = { "#1E63C4", "#00797E", "#6A4BC4", "#1F7A4D", "#44708F", "#4B3FB5", "#006F8E", "#4F7A42" },
  },
  warm = {
    dark = { "#F0A35E", "#EF8FB5", "#E8C95A", "#F08A6B", "#D9A6E0", "#C9B48A", "#F5B8A0", "#E07FA0" },
    light = { "#A85B00", "#B0356E", "#7A6A00", "#B0421F", "#8A3F96", "#75603A", "#9C4A2E", "#A02C55" },
  },
}
local ROLES = table.freeze({ "primary", "tertiary", "secondary" })
local MONO_FADES = table.freeze({ 0, 0.5, 0.25, 0.65, 0.12, 0.38 })
local TOO_CLOSE = 80 -- distance in RGB under which two series look the same
local SECOND_ROUND = 0.45 -- how far the colors of the second round move to the text color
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
local GRAFANA_NAMES: { [string]: string? } = {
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

local LIGHT_LIMIT, LIGHT_FADE = 0.62, 0.32 -- on a light page, brighter colors than this get darker

local M = {}

local built: { [string]: { string }? } = {}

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

local function channels(hex: string): (number, number, number)
  local value = tonumber(string.sub(hex, 2, 7), 16) or 0
  return value // 65536, value // 256 % 256, value % 256
end

-- `amount` of the way from one hex color to another.
function M.mix(a: string, b: string, amount: number): string
  local r1, g1, b1 = channels(a)
  local r2, g2, b2 = channels(b)

  local function between(from: number, to: number): number
    return math.floor(from + (to - from) * amount + 0.5)
  end

  return string.format("#%02X%02X%02X", between(r1, r2), between(g1, g2), between(b1, b2))
end

-- The color behind the charts.
function M.surface(): string
  return noctalia.getColor("surface_container") or (if noctalia.isDarkMode() then "#202020" else "#F0F0F0")
end

-- Changes with the theme: drawings kept from another one are out of date.
function M.stamp(): string
  return `{noctalia.isDarkMode()}{noctalia.getColor("primary") or ""}{noctalia.getColor("tertiary") or ""}{noctalia.getColor(
    "on_surface"
  ) or ""}`
end

-- Does the user want fewer colors than the ones Grafana fixed?
local function isPlain(paletteName: string): boolean
  return paletteName == "single" or paletteName == "neutral"
end

-- One color fading into the card. Neighbors are far apart, because they are the ones read together.
local function mono(base: string): { string }
  local colors = table.create(#MONO_FADES) :: { string }

  for i, fade in MONO_FADES do
    colors[i] = M.mix(base, M.surface(), fade)
  end

  return colors
end

local function distance(a: string, b: string): number
  local r1, g1, b1 = channels(a)
  local r2, g2, b2 = channels(b)

  return math.sqrt((r1 - r2) ^ 2 + (g1 - g2) ^ 2 + (b1 - b2) ^ 2)
end

-- The theme picks its own colors, so a color that looks like one of them gives way.
local function distinct(colors: { string }): { string }
  local kept: { string } = {}
  local roles: { string } = {}

  for _, color in colors do
    local own = if string.sub(color, 1, 1) == "#" then nil else noctalia.getColor(color)
    local shown = own or color
    local isKnown = string.sub(shown, 1, 1) ~= "#"

    for _, role in roles do
      isKnown = isKnown or distance(shown, role) < TOO_CLOSE
    end

    if not isKnown then
      table.insert(kept, shown)

      if own then
        table.insert(roles, shown)
      end
    end
  end

  return kept
end

local function seriesColors(name: string): { string }
  local isDark = noctalia.isDarkMode()
  local primary = noctalia.getColor("primary") or "#A0A0FF"
  local ink = noctalia.getColor("on_surface") or (if isDark then "#FFFFFF" else "#000000")
  local key = `{name}:{M.stamp()}`
  local known = built[key]

  if known then
    return known
  end

  local pair = PALETTES[name]
  local colors = if pair
    then distinct(if isDark then pair.dark else pair.light)
    else mono(if name == "neutral" then ink else primary)

  for i = 1, #colors do
    table.insert(colors, M.mix(colors[i], ink, SECOND_ROUND))
  end

  built[key] = colors

  return colors
end

-- Grafana draws on dark pages by default: its yellows vanish on a light one.
local function readable(color: string): string
  if noctalia.isDarkMode() then
    return color
  end

  local r, g, b = channels(color)
  local brightness = (0.299 * r + 0.587 * g + 0.114 * b) / 255

  return if brightness > LIGHT_LIMIT then M.mix(color, "#000000", LIGHT_FADE) else color
end

-- The color of a series: the one Grafana fixed, or its place in the palette.
function M.series(index: number, name: string?, mode: string, paletteName: string): string
  local fixed = if name and not isPlain(paletteName) then grafanaColor(name) else nil

  if fixed then
    return readable(fixed)
  end

  if mode == "grafana" and not isPlain(paletteName) then
    return readable(GRAFANA_SERIES[(index - 1) % #GRAFANA_SERIES + 1])
  end

  local colors = seriesColors(paletteName)

  return colors[(index - 1) % #colors + 1]
end

-- The color of a value that has none of its own.
function M.accent(paletteName: string): string
  if paletteName == "neutral" then
    return "on_surface"
  end

  return if paletteName == "theme" or paletteName == "single" then "primary" else seriesColors(paletteName)[1]
end

-- The color of one of the values of a summary.
function M.resource(index: number, paletteName: string): string
  return if paletteName == "theme" then ROLES[(index - 1) % #ROLES + 1] else M.accent(paletteName)
end

-- A color without the alpha it came with ("outline/0.5", "#11223344").
function M.base(color: string): string
  if string.sub(color, 1, 1) == "#" then
    return string.sub(color, 1, 7)
  end

  return string.match(color, "^[^/]+") or color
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
