--!strict
-- Keeps a widget in step with the service: which card it shows, its state, and the heartbeat that
-- makes the service fetch it.

local cardlib = require("./card.luau")
local cardstates = require("./cardstates.luau")
local keys = require("./keys.luau")
local types = require("./types.luau")

export type Viewer = {
  id: string, -- one per widget instance
  isBar: boolean, -- without a card in its settings, it shows those the user chose in the panel
  references: { string }, -- card ids or titles, as in the settings
  cards: { types.Card }, -- a missing card leaves false
  settingOf: { number }, -- cards[i] comes from references[settingOf[i]]
  config: types.PublishedConfig?,
  states: cardstates.CardStates,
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

-- The ids or titles of the cards, and which setting each comes from.
local function wantedOf(self: Viewer): ({ string }, { number })
  local wanted: { string }, settingOf: { number } = {}, {}

  for i, reference in self.references do
    local pinned = if self.isBar and reference == "" and self.config then self.config.layout.bar else nil

    for _, id in pinned or { reference } do
      table.insert(wanted, id)
      table.insert(settingOf, i)
    end
  end

  return wanted, settingOf
end

-- Finds the cards again; says whether they are others.
local function resolve(self: Viewer): boolean
  local before = {}

  for i, card in self.cards do
    before[i] = if card then card.id else ""
  end

  local wanted, settingOf = wantedOf(self)
  local hasChanged = #wanted ~= #before
  self.cards, self.settingOf = {}, settingOf

  for i, reference in wanted do
    local card = cardlib.resolve(self.config, reference)
    hasChanged = hasChanged or before[i] ~= (if card then card.id else "")
    self.cards[i] = card or (false :: any)

    if card then
      cardstates.follow(self.states, card.id)
    end
  end

  return hasChanged
end

-- A service that has just started, for the first time or again, knows of no widget.
local function follow(self: Viewer, config: types.PublishedConfig?)
  local isNewService = config ~= nil and (self.config == nil or self.config.startedAt ~= config.startedAt)
  self.config = config

  if resolve(self) or isNewService then
    M.beat(self)
    noctalia.setUpdateInterval(RETRY_MS) -- and then as `tick` says
  end
end

function M.new(kind: string, references: { string }, onChange: () -> ()): Viewer
  local self: Viewer = {
    id = `{kind}-{noctalia.nowMs() % 100000}-{math.random(1000, 9999)}`,
    isBar = kind == "bar",
    references = references,
    cards = {},
    settingOf = {},
    states = cardstates.new(onChange),
    lastBeat = 0,
    onChange = onChange,
  }
  follow(self, noctalia.state.get(keys.CONFIG))

  noctalia.state.watch(keys.CONFIG, function(config)
    follow(self, config)
    self.onChange()
  end)

  return self
end

function M.state(self: Viewer, index: number): types.CardState?
  local card = self.cards[index]
  return if card then self.states.byId[card.id] else nil
end

-- A card still without data asks again soon.
local function isMissing(self: Viewer): boolean
  for _, card in self.cards do
    local state = if card then self.states.byId[card.id] else nil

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
