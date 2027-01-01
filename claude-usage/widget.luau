--!strict
-- [[widget]] The five hours and the seven days of one account, or of all. A click opens the panel.

local account = require("./lib/account.luau")
local designs = require("./widget/designs.luau")
local keys = require("./lib/keys.luau")
local limits = require("./lib/limits.luau")
local mirror = require("./shared/mirror.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

local TICK_MS = 30000 -- the time that is left changes by the minute

local function look(): designs.Look
  local glyph = noctalia.getConfig("glyph")

  return {
    design = (noctalia.getConfig("design") or "stacked") :: any, -- a select of the manifest
    beside = (noctalia.getConfig("beside") or "none") :: any,
    hasPace = noctalia.getConfig("pace") == true,
    glyph = if type(glyph) == "string" and glyph ~= "" then glyph else "sparkles",
    isVertical = barWidget.isVertical(),
    now = noctalia.nowMs() // 1000,
  }
end

local function addWindow(rows: { TooltipRow }, name: string, one: limits.Window?, now: number)
  if one then
    table.insert(rows, { key = name, value = text.window(limits.current(one, now), now) })
  end
end

local function describe(one: account.Account, now: number): { TooltipRow }
  local rows: { TooltipRow } = { { key = one.name, value = text.trouble(one) or text.plan(one.plan) } }
  local known = one.limits

  if known then
    addWindow(rows, noctalia.tr("five"), known.five, now)
    addWindow(rows, noctalia.tr("week"), known.week, now)

    for _, model in known.models do
      addWindow(rows, model.name, model.window, now)
    end
  end

  return rows
end

local function tooltip(state: account.State?, shown: { account.Account }, now: number): { TooltipRow }
  if state == nil or #state.accounts == 0 or state.isMissing then
    local key = if state and state.isMissing then "trouble.missing" else "trouble.empty"
    local isWaiting = state == nil or state.at == nil

    return { { key = "Claude", value = noctalia.tr(if isWaiting then "waiting" else key) } }
  end

  local rows: { TooltipRow } = {}

  for _, one in shown do
    local lines = describe(one, now)
    table.move(lines, 1, #lines, #rows + 1, rows)
  end

  return rows
end

local function draw()
  local state: account.State? = mirror.get(keys.STATE)
  local own = look()
  local name = tostring(noctalia.getConfig("account") or "")
  local wanted = tostring(noctalia.getConfig("which") or "in_use")
  local shown = if state then account.chosen(state.accounts, wanted, name) else {}
  local known: { account.Account } = {}

  for _, one in shown do
    if one.limits then
      table.insert(known, one)
    end
  end

  barWidget.render(if #known > 0 then designs.draw(known, own) else designs.icon(own, "on_surface_variant/0.5"))
  barWidget.setTooltip(tooltip(state, shown, own.now))
end

function onConfigChanged()
  style.follow()
  draw()
end

function update()
  draw()
end

function onClick()
  noctalia.togglePanel(keys.PANEL_ID)
end

style.follow()
noctalia.setUpdateInterval(TICK_MS)
mirror.watch(keys.STATE, draw)
draw()
