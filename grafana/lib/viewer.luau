--!strict
-- Keeps a widget in step with the service: which card it shows, its state, and the heartbeat that
-- makes the service fetch it.

local cardlib = require("./card.luau")
local keys = require("./keys.luau")
local types = require("./types.luau")

export type Viewer = {
  id: string, -- one per widget instance
  references: { string }, -- card ids or titles, as in the settings
  cards: { types.Card }, -- cards[i] is references[i]; a missing card leaves false
  config: types.PublishedConfig?,
  states: { [string]: types.CardState? },
  watched: { [string]: boolean? },
  lastBeat: number,
  onChange: () -> (),
}

local BEAT_MS, BEAT_SLACK_MS = 30000, 2500
local RETRY_MS, RETRY_JITTER_MS = 2000, 1500

local M = {}

-- A setting of the widget, or `fallback` when it is missing or empty.
function M.setting(key: string, fallback: any): any
  local value = noctalia.getConfig(key)
  return if value == nil or value == "" then fallback else value
end

function M.beat(self: Viewer, isRefresh: boolean?)
  local ids: { string } = {}

  for _, card in self.cards do
    if card and table.find(ids, card.id) == nil then
      table.insert(ids, card.id)
    end
  end

  self.lastBeat = noctalia.nowMs()
  noctalia.state.set(keys.HEARTBEAT, { id = self.id, cards = ids, refresh = isRefresh, t = self.lastBeat })
end

local function watch(self: Viewer, id: string)
  if self.watched[id] then
    return
  end

  self.watched[id] = true
  self.states[id] = noctalia.state.get(`{keys.CARD_PREFIX}{id}`)

  noctalia.state.watch(`{keys.CARD_PREFIX}{id}`, function(state)
    self.states[id] = state
    self.onChange()
  end)
end

local function resolve(self: Viewer)
  local before = {}

  for i, card in self.cards do
    before[i] = if card then card.id else ""
  end

  local hasChanged = false

  for i, reference in self.references do
    local card = cardlib.resolve(self.config, reference)
    hasChanged = hasChanged or before[i] ~= (if card then card.id else "")
    self.cards[i] = card or (false :: any)

    if card then
      watch(self, card.id)
    end
  end

  if hasChanged then
    M.beat(self)
  end
end

function M.new(kind: string, references: { string }, onChange: () -> ()): Viewer
  local self: Viewer = {
    id = `{kind}-{noctalia.nowMs() % 100000}-{math.random(1000, 9999)}`,
    references = references,
    cards = {},
    config = noctalia.state.get(keys.CONFIG),
    states = {},
    watched = {},
    lastBeat = 0,
    onChange = onChange,
  }
  resolve(self)

  noctalia.state.watch(keys.CONFIG, function(config)
    self.config = config
    resolve(self)
    self.onChange()
  end)

  return self
end

function M.state(self: Viewer, index: number): types.CardState?
  local card = self.cards[index]
  return if card then self.states[card.id] else nil
end

-- Heartbeats share one key, so one can overwrite another; a card still without data asks again soon.
local function isMissing(self: Viewer): boolean
  for _, card in self.cards do
    local state = if card then self.states[card.id] else nil

    if card and (state == nil or (state.model == nil and not state.isLoading and state.status ~= "error")) then
      return true
    end
  end

  return false
end

-- Call on every update(). Returns how long to wait for the next one.
function M.tick(self: Viewer): number
  local isIncomplete = isMissing(self)

  if isIncomplete or noctalia.nowMs() - self.lastBeat >= BEAT_MS - BEAT_SLACK_MS then
    M.beat(self)
  end

  return if isIncomplete then RETRY_MS + math.random(0, RETRY_JITTER_MS) else BEAT_MS
end

-- Opens the panel at the widget's first card, or with that card in full.
function M.openPanel(self: Viewer, isDetail: boolean)
  local card = self.cards[1]

  if card then
    noctalia.state.set(keys.FOCUS, { id = card.id, detail = isDetail, t = noctalia.nowMs() })
  end

  local isCompact = M.setting("layout", "summary") == "compact" and not isDetail
  noctalia.togglePanel(if isCompact then keys.COMPACT_ID else keys.PANEL_ID)
end

return table.freeze(M)
