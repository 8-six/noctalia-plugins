--!strict
-- The limits of a plan, as Claude Code answers `get_usage`. Its shape is marked experimental, so each field is checked.

export type Window = { share: number, resetsAt: number? }
export type Model = { name: string, window: Window }
-- What is paid for beyond the plan, in the currency's own unit.
export type Extra = { used: number, limit: number?, currency: string }
export type Limits = { five: Window?, week: Window?, models: { Model }, extra: Extra? }

-- `limits` is nil with a plan when they could not be read.
export type Reply = { plan: string?, hasPlan: boolean, limits: Limits? }

local CENTS = 100
local MODELS: { { string } } = { { "seven_day_opus", "Opus" }, { "seven_day_sonnet", "Sonnet" } }

local M = { FIVE_HOURS = 5 * 3600, WEEK = 7 * 86400 }

-- Seconds from a time like 2027-01-01T09:30:00.123+00:00, or nil.
function M.seconds(stamp: unknown): number?
  if type(stamp) ~= "string" then
    return nil
  end

  local year, month, day, hour, minute, second = string.match(stamp, "^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")

  if year == nil then
    return nil
  end

  local at = os.time({
    year = tonumber(year) :: number,
    month = tonumber(month) :: number,
    day = tonumber(day) :: number,
    hour = tonumber(hour) :: number,
    min = tonumber(minute) :: number,
    sec = tonumber(second) :: number,
  })
  local sign, hours, minutes = string.match(stamp, "([%+%-])(%d%d):(%d%d)$")
  local shift = if sign then (tonumber(hours) :: number) * 3600 + (tonumber(minutes) :: number) * 60 else 0

  return if sign == "-" then at + shift else at - shift
end

local function window(raw: any): Window?
  local percent = if type(raw) == "table" then tonumber(raw.utilization) else nil

  return if percent then { share = math.clamp(percent / 100, 0, 1), resetsAt = M.seconds(raw.resets_at) } else nil
end

local function models(raw: any): { Model }
  local found: { Model } = {}

  for _, one in if type(raw.model_scoped) == "table" then raw.model_scoped else {} do
    local known = window(one)

    if known and type(one.display_name) == "string" then
      table.insert(found, { name = one.display_name, window = known })
    end
  end

  -- The fields that older versions have instead of the list.
  for _, field in if #found == 0 then MODELS else {} do
    local known = window(raw[field[1]])

    if known then
      table.insert(found, { name = field[2], window = known })
    end
  end

  return found
end

local function extra(raw: any): Extra?
  if type(raw) ~= "table" or raw.is_enabled ~= true then
    return nil
  end

  local limit = tonumber(raw.monthly_limit)

  return {
    used = (tonumber(raw.used_credits) or 0) / CENTS,
    limit = if limit then limit / CENTS else nil,
    currency = if type(raw.currency) == "string" then raw.currency else "USD",
  }
end

-- From the decoded answer, or nil when it is not one.
function M.read(raw: unknown): Reply?
  local outer: any = if type(raw) == "table" then (raw :: any).response else nil
  local reply = if type(outer) == "table" and outer.subtype == "success" then outer.response else nil

  if type(reply) ~= "table" then
    return nil
  end

  local rates = reply.rate_limits

  return {
    plan = if type(reply.subscription_type) == "string" then reply.subscription_type else nil,
    hasPlan = reply.rate_limits_available == true,
    limits = if type(rates) == "table"
      then {
        five = window(rates.five_hour),
        week = window(rates.seven_day),
        models = models(rates),
        extra = extra(rates.extra_usage),
      }
      else nil,
  }
end

-- A window that is over is empty until the next use starts another.
function M.current(one: Window, now: number): Window
  return if one.resetsAt and one.resetsAt <= now then { share = 0, resetsAt = nil } else one
end

-- How much of the window is over, which is what would be used at an even pace.
function M.pace(one: Window, length: number, now: number): number?
  return if one.resetsAt then math.clamp(1 - (one.resetsAt - now) / length, 0, 1) else nil
end

return table.freeze(M)
