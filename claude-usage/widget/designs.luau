--!strict
-- What the bar widget draws: one account with an icon, or all of them with their first letter.

local account = require("../lib/account.luau")
local label = require("../shared/label.luau")
local limits = require("../lib/limits.luau")
local pair = require("../shared/pair.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Beside = "none" | "percent" | "time"
export type Look = {
  design: pair.Design | "pill",
  beside: Beside,
  hasPace: boolean,
  glyph: string,
  isVertical: boolean,
  now: number,
}

local ICON, SMALL_ICON = 15, 13 -- the first as in the other widgets
local QUIET = "on_surface_variant"
local PILL_WIDTH, PILL_TIME, PILL_NARROW = 78, 116, 58
local NUMBER_WIDTH = 30 -- of "100%", so that the bar does not move with the number
local NONE: limits.Window = { share = 0, resetsAt = nil }

local M = {}

local function windows(one: account.Account, now: number): (limits.Window, limits.Window)
  local known = one.limits
  local five = if known then known.five else nil
  local week = if known then known.week else nil

  return limits.current(five or NONE, now), limits.current(week or NONE, now)
end

local function levels(one: account.Account, look: Look): (pair.Level, pair.Level)
  local five, week = windows(one, look.now)

  return {
    share = five.share,
    color = style.five(five.share),
    mark = if look.hasPace then limits.pace(five, limits.FIVE_HOURS, look.now) else nil,
  }, {
    share = week.share,
    color = style.week(week.share),
    mark = if look.hasPace then limits.pace(week, limits.WEEK, look.now) else nil,
  }
end

local function word(words: string, color: string?): UiNode
  return label.value(words, {
    fontSize = style.TYPE.dense,
    fontWeight = "semibold",
    color = color,
  })
end

local function initial(one: account.Account): UiNode
  return word(string.upper(string.match(one.name, `^{utf8.charpattern}`) or ""), QUIET)
end

function M.icon(look: Look, color: string): UiNode
  return ui.glyph({ key = "icon", name = look.glyph, size = ICON, color = color })
end

local function beside(one: account.Account, look: Look): UiNode?
  local five = windows(one, look.now)

  if look.beside == "percent" then
    return ui.row({ key = "number", minWidth = style.text(NUMBER_WIDTH), align = "center" }, {
      word(text.percent(five.share), if five.share >= style.HOT then "error" else nil),
    })
  elseif look.beside == "time" and five.resetsAt then
    return word(text.reset(five, look.now), QUIET)
  end

  return nil
end

local function pill(one: account.Account, look: Look, isAlone: boolean): UiNode
  local first, second = levels(one, look)
  local five = windows(one, look.now)
  local words: { UiNode } = {
    if isAlone then ui.glyph({ name = look.glyph, size = SMALL_ICON, color = QUIET }) else initial(one),
    word(text.percent(five.share)),
  }
  local hasTime = look.beside == "time" and five.resetsAt ~= nil

  if hasTime then
    table.insert(words, word(text.reset(five, look.now), QUIET))
  end

  local width = if hasTime then PILL_TIME elseif isAlone then PILL_WIDTH else PILL_NARROW

  return pair.pill(first, second, words, style.text(width))
end

local function bars(one: account.Account, look: Look, isAlone: boolean): UiNode
  local first, second = levels(one, look)
  local design: pair.Design = if look.design == "pill" then "thin" else look.design
  local room: pair.Room = if look.isVertical then "vertical" elseif isAlone then "wide" else "narrow"
  local children: { UiNode } = {
    if isAlone then M.icon(look, QUIET) else initial(one),
    pair.draw(design, first, second, room),
  }
  table.insert(children, beside(one, look) :: any)
  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if look.isVertical then ui.column else ui.row

  return box(
    { key = one.id, gap = if look.isVertical then style.GAP.mark else style.GAP.icon, align = "center" },
    children
  )
end

-- Only accounts with limits.
function M.draw(accounts: { account.Account }, look: Look): UiNode
  local isPill = look.design == "pill" and not look.isVertical
  local nodes: { UiNode } = {}

  for i, one in accounts do
    nodes[i] = if isPill then pill(one, look, #accounts == 1) else bars(one, look, #accounts == 1)
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if look.isVertical then ui.column else ui.row

  return box({ key = "status", gap = if isPill then style.SPACE.xs else style.GAP.block, align = "center" }, nodes)
end

return table.freeze(M)
