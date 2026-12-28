--!strict
-- The keys of the list, by the chords in `capture_keys` of the manifest. The filter keeps the letters and Enter.

local client = require("../lib/client.luau")
local gestures = require("./gesture.luau")
local selections = require("./selection.luau")

type Keys = { [string]: ((self: selections.Selection) -> ())? }

local PAGE, ALL = 10, 1000 -- rows

local function mover(step: number): (self: selections.Selection) -> ()
  return function(self)
    selections.move(self, step)
  end
end

local function expander(isOpen: boolean): (self: selections.Selection) -> ()
  return function(self)
    local row = selections.current(self)

    if row and selections.canExpand(self, row) then
      selections.expand(self, row.id, isOpen)
    end
  end
end

local function finisher(signal: client.Signal): (self: selections.Selection) -> ()
  return function(self)
    local row = selections.current(self)

    if row then
      selections.confirmOrFinish(self, row, signal)
    end
  end
end

local function back(self: selections.Selection)
  selections.details(self, nil)
end

local EVERYWHERE: Keys = {
  Delete = finisher("TERM"),
  ["shift+Delete"] = finisher("KILL"),
  ["ctrl+f"] = selections.focusFilter,
  ["ctrl+k"] = function(self)
    self.host.onSetup()
  end,
}

local ON_DETAILS: Keys = { ["ctrl+i"] = back, ["alt+Left"] = back }

local ON_LIST: Keys = {
  Up = mover(-1),
  Down = mover(1),
  Page_Up = mover(-PAGE),
  Page_Down = mover(PAGE),
  ["ctrl+Home"] = mover(-ALL),
  ["ctrl+End"] = mover(ALL),
  ["alt+Left"] = expander(false),
  ["alt+Right"] = expander(true),
  ["ctrl+s"] = selections.sortByNext,
  ["ctrl+r"] = function(self)
    selections.sortBy(self, self.column)
  end,
  ["ctrl+t"] = function(self)
    selections.showApps(self, not selections.isByApp(self))
  end,
  ["ctrl+i"] = function(self)
    local row = selections.target(self)

    if row then
      selections.details(self, row.id)
    end
  end,
}

local M = {}

-- Enter in the filter.
function M.enter(self: selections.Selection)
  local row = selections.target(self)

  if row then
    gestures.perform(self, "enter", row)
  end
end

function M.press(self: selections.Selection, chord: string)
  local keys = if self.detailed then ON_DETAILS else ON_LIST
  local act = EVERYWHERE[chord] or keys[chord]

  if act and noctalia.getConfig("shortcuts") ~= false then
    act(self)
  end
end

return table.freeze(M)
