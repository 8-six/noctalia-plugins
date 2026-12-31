--!strict
-- The card that says whether something stands in the way of the updates, with a report to copy for who helps.

local label = require("../shared/label.luau")
local problem = require("../lib/problem.luau")
local snapshot = require("../lib/snapshot.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")

type Fact = { key: string, value: string, detail: string?, isGood: boolean }

local GLYPH = 16
local MINUTE_MS = 60000
local LITTLE_BYTES = 10e9 -- an image of Vanilla OS takes some gigabytes, and is there twice while it is written

local M = {}

function M.isLittle(freeBytes: number?): boolean
  return freeBytes ~= nil and freeBytes < LITTLE_BYTES
end

local function check(current: snapshot.Snapshot): Fact
  local found = current.checkProblem

  return {
    key = "check",
    value = if found then text.cause(found) else text.lastCheck(current),
    detail = if found then text.advice(found) else nil,
    isGood = found == nil,
  }
end

local function lastFailure(last: snapshot.Failure?): Fact
  if last == nil then
    return { key = "failure", value = noctalia.tr("diagnosis.none"), isGood = true }
  end

  local found: problem.Problem = last.problem
  local age = noctalia.nowMs() - last.at
  local key = if age < MINUTE_MS then "diagnosis.failed_now" else "diagnosis.failed"

  return {
    key = "failure",
    value = noctalia.tr(key, { cause = text.cause(found), time = text.duration(age) }),
    detail = found.line,
    isGood = false,
  }
end

local function draw(fact: Fact, width: number): UiNode
  local room = width - GLYPH - style.GAP.block
  local words = {
    label.quiet(noctalia.tr(`diagnosis.{fact.key}`), { key = "name", maxWidth = room }),
    label.value(fact.value, { key = "value", maxWidth = room, maxLines = 2 }),
  }

  if fact.detail and fact.detail ~= "" then
    table.insert(words, label.quiet(fact.detail, { key = "detail", maxWidth = room, maxLines = 3 }))
  end

  return ui.row({ key = fact.key, gap = style.GAP.block, align = "start" }, {
    ui.glyph({
      key = "glyph",
      name = if fact.isGood then "circle-check" else "alert-triangle",
      size = GLYPH,
      color = if fact.isGood then "on_surface_variant" else "error",
    }),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, words),
  })
end

function M.draw(
  current: snapshot.Snapshot,
  freeBytes: number?,
  width: number,
  hasCopied: boolean,
  onCopy: () -> ()
): UiNode
  local inside = style.inside(width)
  local children = { title.draw(noctalia.tr("diagnosis.title")), draw(check(current), inside) }

  if freeBytes then
    table.insert(
      children,
      draw({
        key = "space",
        value = noctalia.tr("diagnosis.free", { size = text.bytes(freeBytes) }),
        isGood = not M.isLittle(freeBytes),
      }, inside)
    )
  end

  table.insert(children, draw(lastFailure(current.last), inside))

  if current.isBlocked then
    table.insert(children, draw({ key = "blocked", value = noctalia.tr("detail.blocked"), isGood = false }, inside))
  end

  table.insert(
    children,
    ui.button({
      key = "copy",
      text = noctalia.tr(if hasCopied then "diagnosis.copied" else "diagnosis.copy"),
      glyph = if hasCopied then "check" else "copy",
      fontSize = style.TYPE.caption,
      variant = "outline",
      controlSize = "sm",
      contentAlign = "center",
      onClick = onCopy,
    })
  )

  return style.card({ key = "diagnosis" }, children)
end

return table.freeze(M)
