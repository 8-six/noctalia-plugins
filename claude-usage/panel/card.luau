--!strict
-- The card of one account: its two limits beside each other, what it used, and the models of today in one bar.

local account = require("../lib/account.luau")
local folders = require("../lib/folders.luau")
local label = require("../shared/label.luau")
local limits = require("../lib/limits.luau")
local pair = require("../shared/pair.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local MARK = 28
local BLOCKS, BLOCK_GAP, BLOCK_HEIGHT = 14, 3, 8
local NOW_WIDTH, NOW_BEYOND = 2, 6
local BAR_HEIGHT, BAR_GAP, SWATCH = 6, 2, 8
local FADES = { 0.9, 0.5, 0.25 } -- of the color, for the models from the most used on

local M = {}

local function head(one: account.Account, color: string, width: number): UiNode
  local count = #one.usage.sessions
  local children: { UiNode } = {
    ui.row({
      key = "mark",
      width = MARK,
      height = MARK,
      radius = style.round(MARK),
      fill = style.tint(color, 0.25),
      border = color,
      align = "center",
      justify = "center",
    }, { label.value(folders.letters(one.name), { fontSize = style.TYPE.mini, fontWeight = "bold" }) }),
    label.value(one.name, { key = "name", fontWeight = "semibold", fontSize = style.TYPE.body, maxWidth = width / 2 }),
    label.quiet(text.plan(one.plan), { key = "plan" }),
    ui.spacer({ key = "gap", flexGrow = 1 }),
  }

  if count > 0 then
    table.insert(
      children,
      ui.row(
        { key = "sessions", gap = style.SPACE.xs, align = "center", tooltip = table.concat(one.usage.sessions, "\n") },
        {
          ui.glyph({ name = "terminal-2", size = 14, color = "on_surface_variant" }),
          label.quiet(tostring(count)),
        }
      )
    )
  end

  return ui.row({ key = "head", gap = style.SPACE.sm, align = "center" }, children)
end

-- The blocks, and a line where an even pace would be by now.
local function blocks(share: number, color: string, pace: number?, width: number): UiNode
  local lit = pair.lit(share, BLOCKS)
  local size = (width - (BLOCKS - 1) * BLOCK_GAP) / BLOCKS
  local nodes: { UiNode } = {}

  for i = 1, BLOCKS do
    nodes[i] = ui.box({
      width = size,
      height = BLOCK_HEIGHT,
      radius = style.softened(2),
      fill = if i <= lit then color else pair.TRACK,
    })
  end

  local children: { UiNode } = { ui.row({ key = "blocks", width = width, gap = BLOCK_GAP }, nodes) }

  if pace then
    table.insert(
      children,
      ui.box({
        key = "pace",
        width = NOW_WIDTH,
        height = BLOCK_HEIGHT + NOW_BEYOND,
        radius = style.softened(1),
        fill = "on_surface",
        translateX = math.round((width - NOW_WIDTH) * pace) - width,
      })
    )
  end

  return ui.row({ key = "level", width = width, height = BLOCK_HEIGHT + NOW_BEYOND, align = "center" }, children)
end

type Limit = { key: string, window: limits.Window?, length: number, color: (share: number) -> string, tooltip: string? }

local function limit(one: Limit, width: number, now: number): UiNode
  local window = limits.current(one.window or { share = 0, resetsAt = nil }, now)

  return ui.column({ key = one.key, width = width, gap = style.GAP.mark, tooltip = one.tooltip }, {
    ui.row({ key = "words", width = width, gap = style.GAP.icon, align = "center" }, {
      label.quiet(noctalia.tr(one.key)),
      label.value(if one.window then text.percent(window.share) else "–", {
        key = "percent",
        fontSize = 18,
        fontWeight = "semibold",
        color = if window.share >= style.HOT then "error" else nil,
      }),
      ui.spacer({ key = "gap", flexGrow = 1 }),
      label.quiet(text.reset(window, now), { key = "reset" }),
    }),
    blocks(window.share, one.color(window.share), limits.pace(window, one.length, now), width),
  })
end

-- The limits that have no room of their own.
local function others(known: limits.Limits, now: number): string?
  local lines: { string } = {}

  for _, model in known.models do
    table.insert(lines, `{model.name}: {text.window(limits.current(model.window, now), now)}`)
  end

  local extra = known.extra

  if extra then
    local used = text.money(extra.used, extra.currency)
    local value = if extra.limit
      then noctalia.tr("used_of", { used = used, limit = text.money(extra.limit, extra.currency) })
      else used
    table.insert(lines, `{noctalia.tr("extra")}: {value}`)
  end

  return if #lines > 0 then table.concat(lines, "\n") else nil
end

local function limitsRow(known: limits.Limits, width: number, now: number): UiNode
  local half = (width - style.SPACE.lg) // 2
  local five: Limit =
    { key = "five", window = known.five, length = limits.FIVE_HOURS, color = style.five, tooltip = nil }
  local week: Limit =
    { key = "week", window = known.week, length = limits.WEEK, color = style.week, tooltip = others(known, now) }

  return ui.row({ key = "limits", gap = width - 2 * half }, { limit(five, half, now), limit(week, half, now) })
end

local function facts(one: account.Account, width: number): UiNode
  local today, week = one.usage.today, one.usage.week
  local all: { { string } } = {
    { "today", text.tokens(today.tokens), noctalia.tr("cached", { count = text.tokens(today.cached) }) },
    { "seven_days", text.tokens(week.tokens), noctalia.tr("cached", { count = text.tokens(week.cached) }) },
    { "estimated", text.cost(today), noctalia.tr("cost_of_week", { cost = text.cost(week) }) },
    { "lines", text.lines(today), noctalia.tr("lines_of_week", { lines = text.lines(week) }) },
  }
  local cells: { UiNode } = {}

  for i, fact in all do
    cells[i] = ui.column({ key = fact[1], width = width / #all, gap = style.GAP.mark, tooltip = fact[3] }, {
      label.value(fact[2], { fontWeight = "semibold", maxWidth = width / #all - style.SPACE.xs }),
      label.quiet(noctalia.tr(fact[1])),
    })
  end

  return ui.row({ key = "facts" }, cells)
end

-- Three at most: what comes after them counts as one.
local function shares(one: account.Account): { { name: string, tokens: number } }
  local found: { { name: string, tokens: number } } = {}

  for i, family in one.usage.families do
    if i <= #FADES then
      found[i] = { name = family.name, tokens = family.tokens }
    else
      found[#FADES] = { name = noctalia.tr("others"), tokens = found[#FADES].tokens + family.tokens }
    end
  end

  return found
end

local function models(one: account.Account, color: string, width: number): UiNode?
  local parts: { UiNode }, names: { UiNode } = {}, {}
  local list = shares(one)
  local room = width - (#list - 1) * BAR_GAP

  for i, share in list do
    local fill = style.tint(color, FADES[i])
    parts[i] = ui.box({
      width = math.max(BAR_HEIGHT, room * share.tokens / one.usage.today.tokens),
      height = BAR_HEIGHT,
      radius = style.round(BAR_HEIGHT),
      fill = fill,
    })
    names[i] = ui.row({ gap = style.GAP.icon, align = "center" }, {
      ui.box({ width = SWATCH, height = SWATCH, radius = style.softened(2), fill = fill }),
      label.quiet(`{share.name} {text.tokens(share.tokens)}`),
    })
  end

  return if #list > 0
    then ui.column({ key = "models", gap = style.GAP.icon }, {
      ui.row({ key = "bar", width = width, gap = BAR_GAP, clip = true }, parts),
      ui.row({ key = "names", gap = style.SPACE.md }, names),
    })
    else nil
end

function M.draw(one: account.Account, index: number, width: number, now: number): UiNode
  local color = style.account(index)
  local inside = style.inside(width)
  local children: { UiNode } = { head(one, color, inside) }

  local trouble = text.trouble(one)

  if one.limits then
    table.insert(children, limitsRow(one.limits, inside, now))
  end

  if trouble then
    table.insert(children, label.quiet(trouble, { key = "trouble", maxWidth = inside, maxLines = 2 }))
  end

  table.insert(children, facts(one, inside))
  table.insert(children, models(one, color, inside) :: any)

  return style.card(one.id, color, children)
end

return table.freeze(M)
