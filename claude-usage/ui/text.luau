--!strict
-- Numbers and times as they are shown.

local account = require("../lib/account.luau")
local limits = require("../lib/limits.luau")
local usage = require("../lib/usage.luau")

local MINUTE, HOUR, DAY = 60, 3600, 86400
local THOUSAND, MILLION = 1000, 1000000
local CURRENCIES: { [string]: string? } = { USD = "money.usd", EUR = "money.eur", BRL = "money.brl" }

local M = {}

local function decimal(number: string): string
  return (string.gsub(number, "%.", noctalia.tr("decimal_separator")))
end

function M.percent(share: number): string
  return `{math.round(share * 100)}%`
end

function M.tokens(count: number): string
  if count >= MILLION then
    local millions = count / MILLION

    local rounded = string.gsub(string.format(if millions < 10 then "%.1f" else "%.0f", millions), "%.0$", "")

    return noctalia.tr("million", { count = decimal(rounded) })
  elseif count >= THOUSAND then
    return noctalia.tr("thousand", { count = math.round(count / THOUSAND) })
  end

  return tostring(count)
end

function M.money(amount: number, currency: string): string
  local key = CURRENCIES[currency]
  local value = decimal(string.format("%.2f", amount))

  return if key then noctalia.tr(key, { value = value }) else `{value} {currency}`
end

-- With a plus while some of it has no known price.
function M.cost(one: usage.Span): string
  return M.money(one.cost, "USD") .. (if one.isPartial then "+" else "")
end

function M.lines(one: usage.Span): string
  return `+{one.added} −{one.removed}`
end

-- "1h20", "42 min", "4 d".
function M.left(seconds: number): string
  local minutes = math.max(1, math.ceil(seconds / MINUTE))

  if seconds >= 2 * DAY then
    return noctalia.tr("time.days", { count = seconds // DAY })
  elseif minutes >= 60 then
    local hours = minutes // 60

    return if hours < 24
      then noctalia.tr("time.hours", { hours = hours, minutes = string.format("%02d", minutes % 60) })
      else noctalia.tr("time.day_hours", { hours = seconds // HOUR - 24 })
  end

  return noctalia.tr("time.minutes", { count = minutes })
end

-- Until the window starts again, or nothing when nobody knows.
function M.reset(one: limits.Window, now: number): string
  return if one.resetsAt then M.left(one.resetsAt - now) else ""
end

function M.ago(at: number, now: number): string
  local minutes = (now - at) // MINUTE

  return if minutes < 1 then noctalia.tr("time.now") else noctalia.tr("time.ago", { time = M.left(minutes * MINUTE) })
end

function M.plan(plan: string?): string
  if plan == nil then
    return ""
  end

  return string.upper(string.sub(plan, 1, 1)) .. string.sub(plan, 2)
end

-- What keeps the limits of an account away, in a few words.
function M.trouble(one: account.Account): string?
  return if one.answer == "ok" or one.answer == "unknown" then nil else noctalia.tr(`trouble.{one.answer}`)
end

-- "62% · 1h20".
function M.window(one: limits.Window, now: number): string
  local reset = M.reset(one, now)

  return if reset == "" then M.percent(one.share) else `{M.percent(one.share)} · {reset}`
end

return table.freeze(M)
