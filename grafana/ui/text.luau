--!strict
-- Words and numbers as the user reads them.

local types = require("../lib/types.luau")
local units = require("../lib/units.luau")
local util = require("../lib/util.luau")

local MINUTE, HOUR, DAY = 60, 3600, 86400
local DAY_MS = 86400000
local JUST_NOW_SECONDS = 10
local DETAIL_BYTES = 160
local DETAILED_ERRORS: { [string]: boolean } = {
  query = true,
  server = true,
  client = true,
  bad_range = true,
  secret_store_failed = true,
}

local M = {}

-- The translation of `prefix.key`, or nil: `tr` answers an unknown key with the key itself.
function M.optional(key: string): string?
  local text = noctalia.tr(key)
  return if text ~= key then text else nil
end

function M.options(unit: string?, decimals: number?): units.Options
  return { unit = unit, decimals = decimals, separator = units.separator() }
end

function M.value(value: number?, unit: string?, decimals: number?): string
  return units.format(value, M.options(unit, decimals))
end

local function duration(seconds: number): string
  if seconds < MINUTE then
    return noctalia.tr("dur.s", { n = seconds })
  end

  if seconds < HOUR then
    return noctalia.tr("dur.m", { n = seconds // MINUTE })
  end

  if seconds < DAY then
    return noctalia.tr("dur.h", { n = seconds // HOUR })
  end

  return noctalia.tr("dur.d", { n = seconds // DAY })
end

-- How long ago, in the few words that fit beside something else.
function M.since(moment: number?): string
  local seconds = util.ageSeconds(noctalia.nowMs(), moment)
  return if seconds then duration(seconds) else ""
end

function M.age(fetchedAt: number?): string
  local seconds = util.ageSeconds(noctalia.nowMs(), fetchedAt)

  if seconds == nil then
    return ""
  end

  if seconds < JUST_NOW_SECONDS then
    return noctalia.tr("age.now")
  end

  return noctalia.tr("age.ago", { time = duration(seconds) })
end

-- As much of the date as the span needs.
function M.time(ms: number, spanMs: number): string
  local pattern = if spanMs > 3 * DAY_MS then "%d/%m" elseif spanMs > DAY_MS then "%d/%m %H:%M" else "%H:%M"
  return noctalia.formatTime(pattern, ms // 1000)
end

-- A name made only of symbols (".*" of an "All") says nothing.
function M.seriesName(name: string, index: number): string
  if name == "Value" or string.find(name, "[%w\128-\255]") == nil then
    return noctalia.tr("card.series", { n = index })
  end

  return name
end

-- What went wrong, in a sentence.
function M.errorTitle(kind: string?, status: number?): string
  local known = M.optional(`err.{kind or "unknown"}`)
  local text = known or `{noctalia.tr("err.unknown")} ({kind})`

  return if status and status > 0 then `{text} · HTTP {status}` else text
end

-- The part that helps to fix it: Grafana's own message, or why a variable has no value.
function M.errorDetail(state: types.CardState): string?
  local message = util.asText(state.error)

  if state.errorKind == "var_unresolved" then
    local reason = if message then M.optional(`var.{message}`) or message else nil
    return util.shorten(
      noctalia.tr("err.var_detail", { name = state.errorVar or "?", reason = reason or "" }),
      DETAIL_BYTES
    )
  end

  local isUseful = message ~= nil and DETAILED_ERRORS[state.errorKind or ""] == true

  return if isUseful and message then util.shorten(message, DETAIL_BYTES) else nil
end

function M.replyError(reply: types.Reply): string
  local detail = if DETAILED_ERRORS[reply.error or ""] then util.asText(reply.message) else nil
  local title = M.errorTitle(reply.error, reply.status)

  return if detail then `{title}: {util.shorten(detail, DETAIL_BYTES)}` else title
end

-- Tells how an import from outside the panel ended.
function M.notifyImport(reply: types.Reply)
  local title = noctalia.tr("title")

  if reply.choose then
    noctalia.notify(title, noctalia.tr("ipc.import_choose", { title = tostring(reply.dashboardTitle) }))
  elseif reply.ok then
    noctalia.notify(title, noctalia.trp("add.done", #reply.cards))
  else
    noctalia.notifyError(title, M.replyError(reply))
  end
end

return table.freeze(M)
