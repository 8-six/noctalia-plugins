--!strict
-- Numbers with Grafana's units.

export type Options = {
  unit: string?,
  decimals: number?, -- nil picks 3 significant digits
  separator: string?, -- decimal separator
}
type Scale = { factor: number, suffixes: { string }, start: number?, tail: string?, prefix: string?, decimals: number? }

local NO_VALUE = "—"
local MAX_DECIMALS = 6
local MINUTE, HOUR, DAY = 60, 3600, 86400

local SI = table.freeze({ "", "K", "M", "B", "T" })
local IEC_BYTES = table.freeze({ "B", "KiB", "MiB", "GiB", "TiB", "PiB" })
local SI_BYTES = table.freeze({ "B", "kB", "MB", "GB", "TB", "PB" })
local SI_BITS = table.freeze({ "b", "kb", "Mb", "Gb", "Tb" })
local WATTS = table.freeze({ "W", "kW", "MW", "GW" })
local WATT_HOURS = table.freeze({ "Wh", "kWh", "MWh", "GWh" })
local HERTZ = table.freeze({ "Hz", "kHz", "MHz", "GHz" })
local REAIS = table.freeze({ "", "mil", "mi", "bi" })

-- A suffix and nothing else to do.
local GROUPED_DIGITS = 4
local FIXED: { [string]: string? } = { percent = "%", none = "", [""] = "", celsius = "°C", fahrenheit = "°F" }

-- Multiplier to seconds.
local DURATIONS: { [string]: number? } = {
  s = 1,
  dtdurations = 1,
  ms = 1e-3,
  dtdurationms = 1e-3,
  ["µs"] = 1e-6,
  us = 1e-6,
  ns = 1e-9,
  m = MINUTE,
  h = HOUR,
  d = DAY,
}

local SHORT: Scale = { factor = 1000, suffixes = SI }
local SCALED: { [string]: Scale? } = {
  short = SHORT,
  locale = SHORT,
  decimal = SHORT,
  bytes = { factor = 1024, suffixes = IEC_BYTES },
  decbytes = { factor = 1000, suffixes = SI_BYTES },
  kbytes = { factor = 1024, suffixes = IEC_BYTES, start = 2 },
  mbytes = { factor = 1024, suffixes = IEC_BYTES, start = 3 },
  gbytes = { factor = 1024, suffixes = IEC_BYTES, start = 4 },
  bps = { factor = 1000, suffixes = SI_BITS, tail = "/s" },
  Bps = { factor = 1000, suffixes = SI_BYTES, tail = "/s" },
  binBps = { factor = 1024, suffixes = IEC_BYTES, tail = "/s" },
  reqps = { factor = 1000, suffixes = SI, tail = " req/s" },
  ops = { factor = 1000, suffixes = SI, tail = " ops/s" },
  rps = { factor = 1000, suffixes = SI, tail = " rd/s" },
  wps = { factor = 1000, suffixes = SI, tail = " wr/s" },
  watt = { factor = 1000, suffixes = WATTS },
  kwatt = { factor = 1000, suffixes = WATTS, start = 2 },
  watth = { factor = 1000, suffixes = WATT_HOURS },
  kwatth = { factor = 1000, suffixes = WATT_HOURS, start = 2 },
  hertz = { factor = 1000, suffixes = HERTZ },
  currencyBRL = { factor = 1000, suffixes = REAIS, prefix = "R$ ", decimals = 2 },
  currencyUSD = { factor = 1000, suffixes = SI, prefix = "$", decimals = 2 },
  currencyEUR = { factor = 1000, suffixes = SI, prefix = "€", decimals = 2 },
}

-- Largest first: a duration uses the first unit it reaches.
local DURATION_STEPS = table.freeze({
  { size = DAY, suffix = "d" },
  { size = HOUR, suffix = "h" },
  { size = MINUTE, suffix = "min" },
  { size = 1, suffix = "s" },
  { size = 1e-3, suffix = "ms" },
  { size = 1e-6, suffix = "µs" },
  { size = 0, suffix = "ns" },
})

local GLUED: { [string]: boolean } =
  { ["%"] = true, ["°C"] = true, ["°F"] = true, K = true, M = true, B = true, T = true }

local M = { NO_VALUE = NO_VALUE }

-- The decimal separator of the user's language.
function M.separator(): string
  return if noctalia.tr("fmt.decimal_sep") == "," then "," else "."
end

local function autoDecimals(value: number): number
  local size = math.abs(value)

  if size == 0 or size >= 100 then
    return 0
  end

  return if size >= 10 then 1 else 2
end

-- 12345.6 to 12,345.6, or 12.345,6 where the comma is the decimal separator.
local function localized(text: string, separator: string): string
  local sign, whole, rest = string.match(text, "^(%-?)(%d+)%.?(%d*)$")

  if whole == nil then
    return text
  end

  if #whole >= GROUPED_DIGITS then
    local mark = if separator == "," then "." else ","
    whole = string.gsub(string.gsub(string.reverse(whole), "(%d%d%d)", `%1{mark}`), `%{mark}$`, "")
    whole = string.reverse(whole :: string)
  end

  return `{sign}{whole}{if rest and rest ~= "" then separator .. rest else ""}`
end

function M.number(value: number, decimals: number?, separator: string?): string
  local places = math.clamp(math.floor(decimals or autoDecimals(value)), 0, MAX_DECIMALS)
  local scale = 10 ^ places
  local text = string.format(`%.{places}f`, math.floor(value * scale + 0.5) / scale)

  if decimals == nil and places > 0 then
    text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "")
  end

  if text == "-0" then
    text = "0"
  end

  return localized(text, separator or ".")
end

local function scaled(value: number, scale: Scale, options: Options): (string, string)
  local index = scale.start or 1
  local rest = value

  while math.abs(rest) >= scale.factor and index < #scale.suffixes do
    rest /= scale.factor
    index += 1
  end

  local text = M.number(rest, options.decimals or scale.decimals, options.separator)

  return `{scale.prefix or ""}{text}`, `{scale.suffixes[index]}{scale.tail or ""}`
end

local function duration(seconds: number, options: Options): (string, string)
  if seconds == 0 then
    return "0", "s"
  end

  local size = math.abs(seconds)

  for _, step in DURATION_STEPS do
    if size >= step.size then
      local divisor = if step.size > 0 then step.size else 1e-9
      return M.number(seconds / divisor, options.decimals, options.separator), step.suffix
    end
  end

  return NO_VALUE, ""
end

-- "prefix:€", "suffix:rpm", or a name we do not know, shown as it is.
local function customUnit(value: number, unit: string, options: Options): (string, string)
  local kind, custom = string.match(unit, "^(%l+):(.*)$")

  if kind == "suffix" then
    return M.number(value, options.decimals, options.separator), custom or ""
  end

  if kind == "prefix" then
    return scaled(value, { factor = 1000, suffixes = SI, prefix = custom }, options)
  end

  local text, suffix = scaled(value, SHORT, options)

  return text, if suffix == "" then unit else `{suffix} {unit}`
end

-- The number and its unit apart, so a widget can hide the unit or style it.
function M.split(value: number?, options: Options?): (string, string)
  local opts: Options = options or {}

  if value == nil or value ~= value then
    return NO_VALUE, ""
  end

  local unit = opts.unit or "short"

  if unit == "percentunit" then
    return M.number(value * 100, opts.decimals, opts.separator), "%"
  end

  if unit == "bool" then
    return if value ~= 0 then "true" else "false", ""
  end

  local fixed, scale, seconds = FIXED[unit], SCALED[unit], DURATIONS[unit]

  if fixed then
    return M.number(value, opts.decimals, opts.separator), fixed
  end

  if scale then
    return scaled(value, scale, opts)
  end

  if seconds then
    return duration(value * seconds, opts)
  end

  return customUnit(value, unit, opts)
end

-- "42.1%", "250 ms", "R$ 1,23 mil".
local function join(number: string, unit: string): string
  if unit == "" then
    return number
  end

  return if GLUED[unit] then `{number}{unit}` else `{number} {unit}`
end

function M.format(value: number?, options: Options?): string
  return join(M.split(value, options))
end

return table.freeze(M)
