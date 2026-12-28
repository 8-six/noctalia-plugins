--!strict
-- What the pointer did to one chart: where it is, what a click pinned, the range being dragged and
-- the series picked in the legend. The panel, the preview and the desktop widget share it.

local types = require("./types.luau")

export type Sort = { column: number, isDescending: boolean }

-- Columns are zero-based samples of a time chart, or zero-based categories of a column chart.
export type State = {
  column: number?, -- under the pointer
  y: number?, -- 0 at the top of the plot, 1 at the bottom
  pin: number?, -- what a click fixed: a moment in a time chart, a category in a column chart
  from: number?, -- a range being dragged
  to: number?,
  focus: number?, -- the only series shown
  hint: number?, -- the series of the legend or the column of the table under the pointer
  sort: Sort?, -- of a table
}

export type Events = {
  onPoint: (column: number?, y: number?) -> (),
  onPick: ((place: number) -> ())?, -- nil leaves the click to the card
  onBrush: ((column: number) -> ())?, -- the range grows while the pointer is held
  onBrushEnd: (() -> ())?,
  onFocus: (index: number) -> (),
  onHint: (index: number?) -> (),
  onSort: (column: number) -> (),
}

export type Options = {
  onChange: () -> (), -- draw again
  onEnter: ((isIn: boolean) -> ())?, -- the pointer is on the chart or its legend
  canPick: boolean,
  onPick: (() -> ())?, -- after a click that pinned or let go
  onZoom: ((from: number, to: number) -> ())?, -- a range of columns was chosen
}

local MIN_RANGE = 2 -- a shorter drag is a click that slipped

local M = {}

function M.new(): State
  return {}
end

-- The moment of a sample of a time chart.
function M.momentAt(model: types.Model, column: number): number
  return model.fromMs + column / math.max(1, model.buckets - 1) * (model.toMs - model.fromMs)
end

-- The sample closest to a moment, or nil outside the chart.
function M.columnAt(model: types.Model, moment: number): number?
  local span = model.toMs - model.fromMs

  if span <= 0 or moment < model.fromMs or moment > model.toMs then
    return nil
  end

  return math.floor((moment - model.fromMs) / span * (model.buckets - 1) + 0.5)
end

-- Forgets where the pointer was. What a click chose stays.
function M.leave(state: State)
  state.column, state.y, state.hint = nil, nil, nil
end

function M.clear(state: State)
  M.leave(state)
  state.pin, state.focus, state.sort, state.from, state.to = nil, nil, nil, nil, nil
end

local function enter(options: Options, isIn: boolean)
  if options.onEnter then
    options.onEnter(isIn)
  end
end

local function sorted(old: Sort?, column: number): Sort?
  if old == nil or old.column ~= column then
    return { column = column, isDescending = true }
  end

  return if old.isDescending then { column = column, isDescending = false } else nil
end

local function brushEnd(state: State, options: Options, onZoom: (number, number) -> ()): () -> ()
  return function()
    local from, to = state.from, state.to
    state.from, state.to = nil, nil

    if from and to and math.abs(to - from) >= MIN_RANGE then
      onZoom(math.min(from, to), math.max(from, to))
    end

    options.onChange()
  end
end

function M.events(state: State, options: Options): Events
  local onZoom = options.onZoom

  return {
    onPoint = function(column, y)
      if state.column == column and state.y == y then
        return
      end

      state.column, state.y = column, y
      enter(options, column ~= nil)
      options.onChange()
    end,
    onPick = if options.canPick
      then function(place)
        state.pin = if state.pin == place then nil else place
        options.onChange()

        if options.onPick then
          options.onPick()
        end
      end
      else nil,
    onBrush = if onZoom
      then function(column)
        state.from = state.from or column
        state.to = column
        options.onChange()
      end
      else nil,
    onBrushEnd = if onZoom then brushEnd(state, options, onZoom) else nil,
    onFocus = function(index)
      state.focus = if state.focus == index then nil else index
      state.hint = nil
      options.onChange()
    end,
    onHint = function(index)
      if state.hint == index then
        return
      end

      state.hint = index
      enter(options, index ~= nil)
      options.onChange()
    end,
    onSort = function(column)
      state.sort = sorted(state.sort, column)
      options.onChange()
    end,
  }
end

return table.freeze(M)
