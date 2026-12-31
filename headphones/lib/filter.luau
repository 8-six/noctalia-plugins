--!strict
-- What the bands of an equalizer do together. Each is the peaking filter of the RBJ cookbook.

export type Band = { frequency: number, gain: number, quality: number }

local SAMPLE_RATE = 44100
local LOWEST, HIGHEST, STEP = 20, 20000, 5
local TURN = 2 * math.pi / SAMPLE_RATE

local M = {}

-- The squared size of a quadratic of z at an angle, as the parts that go with 1, the cosine and its square.
local function power(first: number, middle: number, last: number): (number, number, number)
  return first * first + middle * middle + last * last - 2 * first * last, 2 * middle * (first + last), 4 * first * last
end

-- The highest gain in dB, never under 0, and its frequency. The logarithm comes last, since the host gives a callback
-- only a few milliseconds.
function M.highest(bands: { Band }): (number, number)
  local filters: { { number } } = {}

  for _, band in bands do
    if band.gain ~= 0 then
      local omega = TURN * band.frequency
      local alpha = math.sin(omega) / (2 * band.quality)
      local amplitude = 10 ^ (band.gain / 40)
      local middle = -2 * math.cos(omega)
      local a, b, c = power(1 + alpha * amplitude, middle, 1 - alpha * amplitude)
      local d, e, f = power(1 + alpha / amplitude, middle, 1 - alpha / amplitude)
      table.insert(filters, { a, b, c, d, e, f })
    end
  end

  local best, where = 1, LOWEST

  for frequency = LOWEST, HIGHEST, STEP do
    local cosine = math.cos(TURN * frequency)
    local square = cosine * cosine
    local ratio = 1

    for _, filter in filters do
      ratio *= (filter[1] + filter[2] * cosine + filter[3] * square) / (filter[4] + filter[5] * cosine + filter[6] * square)
    end

    if ratio > best then
      best, where = ratio, frequency
    end
  end

  return 10 * math.log10(best), where
end

-- As the headphones take a gain or a quality.
function M.hundredths(value: number): number
  return math.round(value * 100)
end

return table.freeze(M)
