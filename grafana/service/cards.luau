--!strict
-- What the panel can do to a card.

local apps = require("./app.luau")
local bento = require("../shared/bento.luau")
local cache = require("./cache.luau")
local cardlib = require("../lib/card.luau")
local importer = require("./importer.luau")
local keys = require("../lib/keys.luau")
local layout = require("../lib/layout.luau")
local pipeline = require("./pipeline.luau")
local query = require("../lib/query.luau")
local syncer = require("./syncer.luau")
local types = require("../lib/types.luau")
local util = require("../lib/util.luau")

type App = apps.App
type Card = types.Card
type ReplyFn = types.ReplyFn

local UNDO_WINDOW_MS = 10 * 60 * 1000
local PREVIEW_MAX_AGE_MS = 30000

-- Fields a patch replaces whole. An empty text clears them.
local PLAIN_FIELDS = table.freeze({
  "range",
  "vars",
  "refresh",
  "sync",
  "span",
  "height",
  "size",
  "bodyHeight",
  "look",
  "colors",
  "connection",
  "warn",
})

local NOT_FOUND: types.Reply = { ok = false, error = "not_found" }

local M = {}

-- Stops following Grafana, so the query can be written by hand. The dashboard is not touched.
local function toOwnQuery(card: Card)
  local source = card.source
  source.kind, card.sync = "query", "off"
  source.notice, source.pending, source.previous = nil, nil, nil
end

local function applyQuery(card: Card, patch: any)
  local spec = card.source.upstream.spec
  local kind = cardlib.kind(card)
  local text = patch.query

  -- A query left as it was keeps every target and what the text does not show.
  if text ~= nil and text ~= query.textFromTarget(spec.targets[1]) then
    local target = query.targetFromText(text, kind)
    spec.targets = if target then { target } else spec.targets
  end

  if patch.datasource then
    spec.datasource = patch.datasource

    for i, old in spec.targets do
      local target = query.targetFromText(query.textFromTarget(old), kind) or old
      target.refId, target.datasource = old.refId, nil
      spec.targets[i] = target
    end
  end
end

local function applyPatch(card: Card, patch: any)
  local target: any = card

  if patch.isDetached then
    toOwnQuery(card)
  end

  for _, field in PLAIN_FIELDS do
    if patch[field] ~= nil then
      target[field] = if patch[field] == "" then nil else patch[field]
    end
  end

  local overrides: { [string]: any } = card.overrides or {}

  for field, value in util.asTable(patch.overrides) do
    overrides[field] = if value == "" then nil else value
  end

  card.overrides = overrides

  if card.source.kind == "query" then
    applyQuery(card, patch)
  end
end

function M.update(app: App, args: any, reply: ReplyFn)
  local card = cardlib.find(app.config.cards, args.id)

  if card == nil then
    reply(NOT_FOUND)
    return
  end

  local limit = card.warn
  applyPatch(card, util.asTable(args.patch))
  app.isPast[card.id] = if card.warn == limit then app.isPast[card.id] else nil
  apps.schedule(app, card.id)
  local saved = apps.save(app)
  reply({ ok = saved, error = if saved then nil else "save_failed", cards = { card.id } })
end

-- Draws unsaved changes: { id, patch } for a card, { create = fields } for a new one. The result
-- goes to its own state key, so a slow preview never overwrites the card.
function M.preview(app: App, args: any, reply: ReplyFn)
  local card: Card? = nil
  local problem: string? = "not_found"

  if args.create then
    card, problem = importer.fromQuery(app, args.create)
  else
    card = util.deepCopy(cardlib.find(app.config.cards, args.id))

    if card then
      applyPatch(card, util.asTable(args.patch))
    end
  end

  if card == nil then
    reply({ ok = false, error = problem })
    return
  end

  pipeline.load(app, card, { maxAgeMs = PREVIEW_MAX_AGE_MS }, function(result)
    local state: types.CardState = {
      status = if result.model then "ok" else "error",
      isLoading = false,
      errorKind = result.error,
      error = result.message,
      errorVar = result.var,
      varOptions = result.varOptions,
      fetchedAt = noctalia.nowMs(),
      isStale = false,
      model = result.model,
    }
    noctalia.state.set(keys.PREVIEW, { token = args.token, state = state })
    reply({ ok = true })
  end)
end

-- Puts the card among those of the bar, or takes it out. Says whether it was there.
local function setInBar(app: App, id: string, isOn: boolean): boolean
  local list = app.config.layout.bar or {}
  local index = table.find(list, id)

  if index then
    table.remove(list, index)
  end

  if isOn then
    table.insert(list, id)
  end

  app.config.layout.bar = if #list > 0 then list else nil

  return index ~= nil
end

-- Shows the card in the bar widgets that name none, after those already there, or takes it out: { id, isOn }.
function M.pin(app: App, args: any, reply: ReplyFn)
  local card = cardlib.find(app.config.cards, args.id)

  if card == nil then
    reply(NOT_FOUND)
    return
  end

  setInBar(app, card.id, args.isOn == true)
  reply({ ok = apps.save(app) })
end

function M.delete(app: App, args: any, reply: ReplyFn)
  local card = cardlib.find(app.config.cards, args.id)

  if card == nil then
    reply(NOT_FOUND)
    return
  end

  local order = app.config.layout.order
  local index = table.find(order, card.id)

  if index then
    table.remove(order, index)
  end

  table.remove(app.config.cards, table.find(app.config.cards, card))
  local isInBar = setInBar(app, card.id, false)
  app.trash = { card = card, index = index, isInBar = isInBar, at = noctalia.nowMs() }
  app.runtime[card.id], app.isPast[card.id] = nil, nil
  app.subscribers[card.id] = nil
  cache.remove(card.id)
  apps.publishCard(app, card.id)
  apps.save(app)
  reply({ ok = true })
end

function M.restore(app: App, args: any, reply: ReplyFn)
  local trash = app.trash

  if trash == nil or trash.card.id ~= args.id or noctalia.nowMs() - trash.at > UNDO_WINDOW_MS then
    reply(NOT_FOUND)
    return
  end

  app.trash = nil
  local order = app.config.layout.order
  table.insert(app.config.cards, trash.card)
  table.insert(order, math.min(trash.index or math.huge, #order + 1), trash.card.id)

  if trash.isInBar then
    setInBar(app, trash.card.id, true)
  end

  apps.schedule(app, trash.card.id)
  apps.save(app)
  reply({ ok = true, cards = { trash.card.id } })
end

function M.duplicate(app: App, args: any, reply: ReplyFn)
  local card = cardlib.find(app.config.cards, args.id)

  if card == nil then
    reply(NOT_FOUND)
    return
  end

  local copy = util.deepCopy(card)
  copy.id = util.newId("c-", apps.takenIds(app))
  copy.warn = nil -- one notification is enough
  importer.add(app, copy)
  apps.save(app)
  reply({ ok = true, cards = { copy.id } })
end

-- Moves the card so it ends at position `to` (1 is first).
function M.move(app: App, args: any, reply: ReplyFn)
  local order = app.config.layout.order
  local from = table.find(order, args.id)
  local to = tonumber(args.to)

  if from == nil or to == nil then
    reply(NOT_FOUND)
    return
  end

  table.remove(order, from)
  table.insert(order, math.clamp(math.floor(to), 1, #order + 1), args.id)
  apps.save(app)
  reply({ ok = true })
end

-- Widths in twelfths and body heights in pixels, by card: { units, bodies, isWide }.
function M.resize(app: App, args: any, reply: ReplyFn)
  for id, units in util.asTable(args.units) do
    local card, width = cardlib.find(app.config.cards, id), tonumber(units)

    if card and width then
      local size: types.CardSize = card.size or ({} :: types.CardSize)

      if args.isWide then
        size.wide = layout.clampUnits(width)
      else
        size.compact = layout.clampUnits(width)
      end

      card.size = size
    end
  end

  for id, body in util.asTable(args.bodies) do
    local card, height = cardlib.find(app.config.cards, id), tonumber(body)

    if card and height then
      card.bodyHeight = layout.clampBody(height)
    end
  end

  reply({ ok = apps.save(app) })
end

-- The cells of all the cards, or none to go back to rows: { places, isWide }.
function M.arrange(app: App, args: any, reply: ReplyFn)
  local places = bento.normalize(args.places)

  if args.isWide then
    app.config.layout.widePlaces = places
  else
    app.config.layout.places = places
  end

  reply({ ok = apps.save(app) })
end

-- Runs `change` on an imported card, then fetches and saves it.
local function changeSource(change: (app: App, card: Card) -> ()): (App, any, ReplyFn) -> ()
  return function(app, args, reply)
    local card = cardlib.find(app.config.cards, args.id)

    if card == nil or not cardlib.isImport(card) then
      reply(NOT_FOUND)
      return
    end

    change(app, card)
    apps.schedule(app, card.id)
    apps.save(app)
    reply({ ok = true })
  end
end

M.undoSync = changeSource(function(_app, card)
  local source = card.source
  local previous = source.previous

  if previous == nil or previous.upstream == nil then
    return
  end

  local current: types.Snapshot = { upstream = source.upstream, version = source.version }
  source.ignoredVersion = source.version
  source.upstream, source.version = previous.upstream, previous.version
  source.previous = current
  source.notice = { kind = "undone", at = os.time() }
end)

M.applySync = changeSource(function(app, card)
  local pending = card.source.pending

  if pending and pending.upstream then
    syncer.apply(app, card, pending.upstream, pending.version)
  end
end)

M.dismissSync = changeSource(function(_app, card)
  local source = card.source
  local notice = source.notice

  if notice and notice.kind ~= "updated" then
    source.ignoredVersion = notice.version or source.ignoredVersion
  end

  source.notice, source.pending = nil, nil
end)

function M.syncNow(app: App, args: any, reply: ReplyFn)
  local card = cardlib.find(app.config.cards, args.id)
  local uid = if card then card.source.uid else nil

  if card == nil or uid == nil then
    reply(NOT_FOUND)
    return
  end

  syncer.dashboard(app, card.connection, uid, true, function(changed, err)
    reply({ ok = err == nil, changed = changed, error = err })
  end)
end

return table.freeze(M)
