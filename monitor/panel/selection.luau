--!strict
-- What the list shows, which of its rows is picked and which one has its details open.

local client = require("../lib/client.luau")
local columns = require("../lib/columns.luau")
local motion = require("../shared/motion.luau")
local process = require("../lib/process.luau")
local rows = require("../lib/rows.luau")
local style = require("../ui/style.luau")
local trails = require("../lib/trail.luau")
local views = require("./view.luau")

type Row = rows.Row

export type Tab = "apps" | "processes"

-- A heading being dragged to another place.
export type Drag = {
  id: columns.Id,
  order: { columns.Id }, -- with the column where it would land
  left: number, -- of the column, before
  from: number, -- where the pointer began
  moved: number,
  isMoving: boolean, -- further than a click
}

-- What the list needs from its panel.
export type Host = {
  animator: motion.Animator,
  onChange: () -> (),
  onColumns: (choice: columns.Choice?) -> (), -- saves them, and nil goes back to the usual ones
  onEnter: () -> boolean, -- whether a card that the arrows chose takes Enter
}

export type Selection = {
  host: Host,
  column: rows.Column,
  isDescending: boolean,
  tab: Tab?, -- nil until the user picks one
  list: style.List, -- the design it was last drawn in
  columns: columns.Choice?,
  query: string,
  open: { [string]: boolean? }, -- ids of the apps with their processes below, in the tree
  all: { Row }, -- in order
  shown: { Row }, -- the first ones of them
  picked: string?, -- id of a row
  detailed: string?, -- id of the row on the page of details
  confirming: string?, -- the end that was asked for once, as `<id>:<signal>`
  revealed: string?, -- id of the row to scroll to
  drag: Drag?,
  trail: trails.Trail,
  view: views.View?, -- the one of the rows
  processes: { process.Process }, -- of that view: the host copies all of them each time it is asked
  revision: number, -- changes with whatever the rows draw
  drawn: number, -- the last one that was refreshed
  opening: number, -- counts the times the filter started over
  isFiltering: boolean, -- a filter that starts over takes the keyboard
}

local LIMIT = 40 -- rows to draw: more of them do not fit in the budget of a callback
-- What the pictures of each design leave out until the user changes the columns.
local USUALLY_HIDDEN: { [string]: { columns.Id }? } = { plain = { "threads" }, tree = { "user" } }

local M = {}

function M.new(host: Host): Selection
  return {
    host = host,
    column = "cpu",
    isDescending = true,
    list = "heat",
    query = "",
    open = {},
    all = {},
    shown = {},
    trail = {},
    processes = {},
    revision = 0,
    drawn = -1,
    opening = 0,
    isFiltering = false,
  }
end

local function change(self: Selection)
  self.revision += 1
  self.host.onChange()
end

-- The panel keeps its script between two openings, but starts with an empty filter. The order stays.
function M.reset(self: Selection)
  self.query, self.picked, self.detailed, self.confirming, self.revealed = "", nil, nil, nil, nil
  self.drag, self.view, self.trail = nil, nil, {}
  self.isFiltering = noctalia.getConfig("filter_focus") ~= false
  self.opening += 1
end

function M.isByApp(self: Selection): boolean
  local tab = self.tab or noctalia.getConfig("list_tab")

  if tab == "apps" or tab == "processes" then
    return tab == "apps"
  end

  return self.list == "tree"
end

function M.columnsOf(self: Selection): columns.Choice
  return self.columns or columns.usual(USUALLY_HIDDEN[self.list] or {})
end

local function arranged(self: Selection, view: views.View): { Row }
  local each = rows.matching(rows.byProcess(self.processes), self.query)
  local list = each

  if M.isByApp(self) then
    local processes: { process.Process } = {}

    for i, row in each do
      processes[i] = row.processes[1]
    end

    list = rows.byApp(processes)
  end

  local sorted = rows.sorted(list, self.column, self.isDescending)

  if self.list ~= "tree" then
    return sorted
  end

  return rows.tree(sorted, self, self.open, function(app)
    return view.icons[app] ~= nil
  end)
end

local function find(list: { Row }, id: string?): (Row?, number?)
  for i, row in list do
    if row.id == id then
      return row, i
    end
  end

  return nil, nil
end

-- Call before drawing. It says whether the rows are others than the last time.
function M.refresh(self: Selection, view: views.View): boolean
  local list = style.list()

  if self.view == view and self.list == list and self.drawn == self.revision then
    return false
  end

  if self.view ~= view then
    self.processes = client.processes()
    self.trail = trails.after(self.trail, self.processes)
  end

  self.view, self.list, self.drawn = view, list, self.revision
  self.all = arranged(self, view)

  -- The process of the details can end meanwhile, and the list comes back.
  if self.detailed and not find(self.all, self.detailed) then
    self.detailed = nil
  end

  self.shown = table.move(self.all, 1, math.min(#self.all, LIMIT), 1, {})

  return true
end

function M.sortBy(self: Selection, column: rows.Column)
  if self.column == column then
    self.isDescending = not self.isDescending
  else
    -- Text starts at A, and numbers at the highest.
    self.column, self.isDescending = column, column ~= "name" and column ~= "user"
  end

  change(self)
end

-- Orders by the next column on screen.
function M.sortByNext(self: Selection)
  local ids: { rows.Column } = { "name" }

  for _, id in columns.shown(M.columnsOf(self)) do
    table.insert(ids, id)
  end

  M.sortBy(self, ids[(table.find(ids, self.column) or 0) % #ids + 1])
end

function M.search(self: Selection, query: string)
  self.query, self.confirming = query, nil
  change(self)
end

-- An input takes the keyboard only when it is new.
function M.focusFilter(self: Selection)
  self.isFiltering, self.detailed = true, nil
  self.opening += 1
  change(self)
end

function M.showApps(self: Selection, isByApp: boolean)
  self.tab, self.picked, self.confirming = if isByApp then "apps" else "processes", nil, nil
  change(self)
end

function M.pick(self: Selection, id: string?)
  self.picked, self.confirming = id, nil
  change(self)
end

-- The row that the buttons and the keys act on. A row that nobody sees is not one, but its details stay open.
function M.current(self: Selection): Row?
  if self.detailed then
    return (find(self.all, self.detailed))
  end

  return (find(self.shown, self.picked))
end

-- For what the keyboard opens. Without a picked row it means the first one, as in a launcher.
function M.target(self: Selection): Row?
  return M.current(self) or self.shown[1]
end

function M.rowOf(self: Selection, id: string): Row?
  return (find(self.all, id))
end

function M.move(self: Selection, step: number)
  if #self.shown == 0 then
    return
  end

  local _, index = find(self.shown, self.picked)
  local row = self.shown[math.clamp((index or 0) + step, 1, #self.shown)]
  self.revealed = row.id
  M.pick(self, row.id)
end

function M.details(self: Selection, id: string?)
  self.detailed, self.confirming = id, nil
  self.picked = id or self.picked
  change(self)
end

function M.canExpand(self: Selection, row: Row): boolean
  return self.list == "tree" and #row.processes > 1
end

function M.expand(self: Selection, id: string, isOpen: boolean)
  self.open[id] = isOpen or nil
  change(self)
end

function M.finish(self: Selection, row: Row, signal: client.Signal)
  client.finish(row, signal)
  self.picked, self.detailed, self.confirming = nil, nil, nil
  change(self)
end

function M.isConfirming(self: Selection, row: Row): boolean
  return self.confirming ~= nil and string.find(self.confirming, `{row.id}:`, 1, true) == 1
end

-- For what is easy to hit by mistake, such as a key next to the arrows: the first time it only asks.
function M.confirmOrFinish(self: Selection, row: Row, signal: client.Signal)
  local wanted = `{row.id}:{signal}`

  if self.confirming == wanted then
    M.finish(self, row, signal)
    return
  end

  self.picked, self.confirming = row.id, wanted
  change(self)
end

function M.saveColumns(self: Selection, choice: columns.Choice?)
  self.columns = choice
  self.revision += 1
  self.host.onColumns(choice)
end

return table.freeze(M)
