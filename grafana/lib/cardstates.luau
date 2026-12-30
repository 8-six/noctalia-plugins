--!strict
-- What the service says about the cards an entry shows. Which of them are loading comes apart from the rest, so that a
-- refresh does not send the same data twice.

local keys = require("./keys.luau")
local types = require("./types.luau")

type States = { [string]: types.CardState? }

export type CardStates = {
  byId: States,
  isWatched: { [string]: boolean? },
  loading: { [string]: boolean? },
  onChange: () -> (),
}

local M = {}

local function setLoading(self: CardStates, loading: { [string]: boolean? })
  local hasChanged = false
  self.loading = loading

  for id, state in self.byId do
    local isLoading = loading[id] == true

    if state and state.isLoading ~= isLoading then
      state.isLoading, hasChanged = isLoading, true
    end
  end

  if hasChanged then
    self.onChange()
  end
end

function M.new(onChange: () -> ()): CardStates
  local self: CardStates = {
    byId = {},
    isWatched = {},
    loading = noctalia.state.get(keys.LOADING) or {},
    onChange = onChange,
  }

  noctalia.state.watch(keys.LOADING, function(loading)
    setLoading(self, loading or {})
  end)

  return self
end

function M.follow(self: CardStates, id: string)
  if self.isWatched[id] then
    return
  end

  local key = `{keys.CARD_PREFIX}{id}`

  local function take(state: types.CardState?)
    if state then
      state.isLoading = self.loading[id] == true
    end

    self.byId[id] = state
  end

  self.isWatched[id] = true
  take(noctalia.state.get(key))

  noctalia.state.watch(key, function(state)
    take(state)
    self.onChange()
  end)
end

return table.freeze(M)
