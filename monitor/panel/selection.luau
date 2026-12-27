--!strict
-- What the list shows and which of its rows is picked.

local client = require("../lib/client.luau")
local rows = require("../lib/rows.luau")

type Row = rows.Row

export type Selection = {
  column: rows.Column,
  isDescending: boolean,
  isByApp: boolean,
  query: string,
  shown: { Row },
  picked: string?, -- id of a row
  confirming: string?, -- id of the row that Delete was pressed on once
  revealed: string?, -- id of the row to scroll to
  opening: number, -- counts the times the panel opened
  onChange: () -> (),
}

local LIMIT = 40 -- rows to draw: more of them do not fit in the budget of a callback

local M = {}

function M.new(onChange: () -> ()): Selection
  return {
    column = "cpu",
    isDescending = true,
    isByApp = false,
    query = "",
    shown = {},
    opening = 0,
    onChange = onChange,
  }
end

-- The panel keeps its script between two openings, but starts with an empty filter. The order stays.
function M.reset(self: Selection)
  self.query, self.picked, self.confirming, self.revealed = "", nil, nil, nil
  self.opening += 1
end

function M.refresh(self: Selection)
  local processes = client.processes()
  local all = if self.isByApp then rows.byApp(processes) else rows.byProcess(processes)
  local sorted = rows.sorted(rows.matching(all, self.query), self.column, self.isDescending)
  self.shown = table.move(sorted, 1, math.min(#sorted, LIMIT), 1, {})
end

function M.sortBy(self: Selection, column: rows.Column)
  if self.column == column then
    self.isDescending = not self.isDescending
  else
    -- Text starts at A, and numbers at the highest.
    self.column, self.isDescending = column, column ~= "name" and column ~= "user"
  end

  self.onChange()
end

function M.search(self: Selection, query: string)
  self.query, self.confirming = query, nil
  self.onChange()
end

function M.showApps(self: Selection, isByApp: boolean)
  self.isByApp, self.picked, self.confirming = isByApp, nil, nil
  self.onChange()
end

function M.toggle(self: Selection, id: string)
  self.picked, self.confirming = if self.picked == id then nil else id, nil
  self.onChange()
end

local function pickedIndex(self: Selection): number?
  for i, row in self.shown do
    if row.id == self.picked then
      return i
    end
  end

  return nil
end

function M.current(self: Selection): Row?
  local index = pickedIndex(self)

  return if index then self.shown[index] else nil
end

function M.move(self: Selection, step: number)
  if #self.shown == 0 then
    return
  end

  local row = self.shown[math.clamp((pickedIndex(self) or 0) + step, 1, #self.shown)]
  self.picked, self.revealed, self.confirming = row.id, row.id, nil
  self.onChange()
end

function M.finish(self: Selection, signal: client.Signal)
  local row = M.current(self)

  if row then
    client.finish(row, signal)
    self.picked, self.confirming = nil, nil
    self.onChange()
  end
end

-- Delete is next to the arrows and easy to hit, so it asks for a second press.
function M.confirmOrFinish(self: Selection)
  local row = M.current(self)

  if row == nil then
    return
  elseif self.confirming == row.id then
    M.finish(self, "TERM")
  else
    self.confirming = row.id
    self.onChange()
  end
end

function M.onKey(self: Selection, chord: string)
  if chord == "Up" then
    M.move(self, -1)
  elseif chord == "Down" then
    M.move(self, 1)
  elseif chord == "Delete" then
    M.confirmOrFinish(self)
  end
end

return table.freeze(M)
