--!strict
-- A card as the user sees it: Grafana's panel with the user's edits on top.

local types = require("./types.luau")
local util = require("./util.luau")

type Card = types.Card

export type Effective = {
  spec: types.Spec,
  vars: types.VarMap,
  from: string,
  to: string,
  refreshSeconds: number,
  colors: string,
  title: string,
}

local DEFAULT_REFRESH_SECONDS = 300
local MAX_ALIASES = 5
local OVERRIDABLE = table.freeze({ "title", "type", "unit", "decimals", "min", "max", "reduceCalc", "isStacked" })

local M = { DEFAULT_REFRESH_SECONDS = DEFAULT_REFRESH_SECONDS }

local function override(card: Card, field: string): any
  local value = if card.overrides then card.overrides[field] else nil
  return if value == "" then nil else value
end

local function applyOverrides(card: Card): types.Spec
  local spec: any = util.deepCopy(card.source.upstream.spec)

  for _, field in OVERRIDABLE do
    local value = override(card, field)

    if value ~= nil then
      spec[field] = value
    end
  end

  return spec
end

function M.effective(card: Card): Effective
  local upstream = card.source.upstream
  local spec = applyOverrides(card)
  local vars: types.VarMap = {}

  for _, var in upstream.vars do
    local copy = util.deepCopy(var)
    local chosen = if card.vars then card.vars[var.name] else nil

    if chosen and chosen[1] then
      copy.values = chosen
    end

    vars[var.name] = copy
  end

  local range: types.Range = card.range or upstream.time or {}

  return {
    spec = spec,
    vars = vars,
    from = if spec.timeFrom then `now-{spec.timeFrom}` else range.from or "now-6h",
    to = range.to or "now",
    refreshSeconds = util.parseDuration(card.refresh)
      or util.parseDuration(upstream.refresh)
      or DEFAULT_REFRESH_SECONDS,
    colors = card.colors or "theme",
    title = M.title(card),
  }
end

-- Your title, then Grafana's, then the dashboard's, then the id.
function M.title(card: Card): string
  local source = card.source
  return util.asText(override(card, "title"))
    or util.asText(source.upstream.spec.title)
    or source.dashboardTitle
    or card.id
end

function M.kind(card: Card): string
  return util.asText(override(card, "type")) or card.source.upstream.spec.type
end

function M.isImport(card: Card): boolean
  return card.source.kind == "import"
end

local function findBy(cards: { Card }, matches: (Card) -> boolean): Card?
  for _, card in cards do
    if matches(card) then
      return card
    end
  end

  return nil
end

function M.find(cards: { Card }, id: string?): Card?
  return findBy(cards, function(card)
    return card.id == id
  end)
end

-- The card a widget asked for in its settings: an id, a title, a former title (Grafana renamed the
-- panel), or nothing, which means the first card of the grid.
function M.resolve(config: { cards: { Card }, layout: types.Layout }?, reference: string?): Card?
  if config == nil then
    return nil
  end

  local cards = config.cards

  if reference == nil or reference == "" then
    return M.find(cards, config.layout.order[1]) or cards[1]
  end

  local wanted = string.lower(reference)

  return M.find(cards, reference)
    or findBy(cards, function(card)
      return string.lower(M.title(card)) == wanted
    end)
    or findBy(cards, function(card)
      for _, alias in card.aliases or {} do
        if string.lower(alias) == wanted then
          return true
        end
      end

      return false
    end)
end

-- Keeps the last few titles, so a widget that uses one still finds its card.
function M.rememberTitle(card: Card, old: string?, new: string?)
  if old == nil or old == "" or old == new then
    return
  end

  local aliases = card.aliases or {}

  if table.find(aliases, old) == nil then
    table.insert(aliases, 1, old)
  end

  if #aliases > MAX_ALIASES then
    table.remove(aliases)
  end

  card.aliases = aliases
end

return table.freeze(M)
