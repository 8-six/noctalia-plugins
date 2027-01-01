--!strict
-- What the tokens would cost through the API, in dollars per million. From
-- https://platform.claude.com/docs/en/about-claude/pricing, read on 2027-01-01.

export type Tokens = { input: number, output: number, cacheRead: number, cacheShort: number, cacheLong: number }

-- A cache that is read costs this share of the input.
type Price = { input: number, output: number, read: number }

local MILLION = 1000000
local WRITE_SHORT, WRITE_LONG = 1.25, 2 -- of the input, for five minutes and for one hour
local FAST = 2

local FABLE_5: Price = { input = 10, output = 50, read = 0.1 }
local OPUS_4: Price = { input = 15, output = 75, read = 0.1 }
local OPUS_45: Price = { input = 5, output = 25, read = 0.1 }
local OPUS_55: Price = { input = 4, output = 20, read = 0.05 }
local SONNET_4: Price = { input = 3, output = 15, read = 0.1 }
local SONNET_55: Price = { input = 2, output = 10, read = 0.05 }

local PRICES: { [string]: Price? } = {
  ["fable-5"] = FABLE_5,
  ["fable-5-1"] = { input = 10, output = 50, read = 0.025 },
  ["fable-5-2"] = { input = 8, output = 40, read = 0.025 },
  ["opus-4"] = OPUS_4,
  ["opus-4-1"] = OPUS_4,
  ["opus-4-5"] = OPUS_45,
  ["opus-4-6"] = OPUS_45,
  ["opus-4-7"] = OPUS_45,
  ["opus-4-8"] = OPUS_45,
  ["opus-5"] = OPUS_45,
  ["opus-5-5"] = OPUS_55,
  ["opus-5-6"] = OPUS_55,
  ["sonnet-4"] = SONNET_4,
  ["sonnet-4-5"] = SONNET_4,
  ["sonnet-4-6"] = SONNET_4,
  ["sonnet-5"] = { input = 2, output = 10, read = 0.1 },
  ["sonnet-5-5"] = SONNET_55,
  ["sonnet-5-6"] = SONNET_55,
  ["haiku-4-5"] = { input = 1, output = 5, read = 0.1 },
  ["haiku-5-5"] = { input = 0.1, output = 0.5, read = 0.1 },
}
-- A prompt of more than 100,000 tokens.
local LONG: { [string]: Price? } = {
  ["haiku-5-5"] = { input = 0.5, output = 2.5, read = 0.1 },
}

local M = {}

-- "opus-5-6" from claude-opus-5-6, with or without a date after it. nil for what is not a Claude.
function M.version(model: string): string?
  local family, rest = string.match(model, "claude%-(%l+)%-(%d[%d%-]*)")

  if family == nil or rest == nil then
    return nil
  end

  local major, minor = string.match(rest, "^(%d+)%-?(%d*)")

  -- A number of eight digits is the date.
  if minor == nil or #minor == 0 or #minor > 2 then
    return `{family}-{major or rest}`
  end

  return `{family}-{major or rest}-{minor}`
end

-- nil for a model without a known price.
function M.cost(model: string, tokens: Tokens, isLong: boolean, isFast: boolean): number?
  local version = M.version(model)
  local price = if version then (if isLong then LONG[version] else nil) or PRICES[version] else nil

  if price == nil then
    return nil
  end

  local input = tokens.input
    + tokens.cacheRead * price.read
    + tokens.cacheShort * WRITE_SHORT
    + tokens.cacheLong * WRITE_LONG

  return (input * price.input + tokens.output * price.output) / MILLION * (if isFast then FAST else 1)
end

return table.freeze(M)
