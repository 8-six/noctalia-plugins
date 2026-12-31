--!strict
-- The captured requests as a table, and the field that filters them.

local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local rows = require("../ui/rows.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

-- Without them, a click shows the request.
export type Choice = { chosen: string?, onPick: (number: string) -> () }

local MOST = 100 -- rows; the rest is found with the filter

local M = {}

local function columnsOf(width: number): { rows.Column }
  return rows.fit({
    { width = 48, name = noctalia.tr("table.method"), isMono = true, isQuiet = true },
    { width = 0, name = noctalia.tr("table.path"), isMono = true },
    { width = 44, name = noctalia.tr("table.status"), isMono = true },
    { width = 56, name = noctalia.tr("table.time"), isEnd = true, isQuiet = true },
  }, width)
end

-- One name for all of them would only take the room of the path.
local function sharesHost(shown: { flows.Flow }): boolean
  for _, flow in shown do
    if flow.host ~= shown[1].host then
      return false
    end
  end

  return true
end

local function showing(view: views.View): Choice
  return {
    chosen = view.state.number,
    onPick = function(number)
      view.update(function(state)
        state.number, state.isCopying, state.hasMore = number, false, false
      end)
      view.send("detail", number)
    end,
  }
end

local function shownOf(view: views.View): ({ flows.Flow }, number)
  return flows.matching(view.flows, view.state.group, view.state.typed, nil, MOST)
end

function M.filter(view: views.View): UiNode
  return ui.input({
    key = "filter",
    value = view.state.typed,
    placeholder = noctalia.tr("capture.filter"),
    controlSize = "sm",
    flexGrow = 1,
    onChange = function(typed)
      view.update(function(state)
        state.typed = typed
      end)
    end,
  })
end

-- What `draw` takes, up to `most`.
function M.heightOf(view: views.View, most: number): number
  local shown, count = shownOf(view)
  local lines = math.max(1, #shown) + (if count > #shown then 1 else 0)

  return math.min(most, rows.headingHeight() + rows.lines(lines))
end

function M.draw(view: views.View, width: number, most: number, choice: Choice?): UiNode
  local own = choice or showing(view)
  local shown, count = shownOf(view)
  local columns = columnsOf(width)
  local items: { rows.Item } = {}
  local isShort = #shown > 0 and sharesHost(shown)

  if #shown == 0 then
    return kit.note("none", noctalia.tr("table.none"), width)
  elseif count > #shown then
    table.insert(items, rows.words("older", noctalia.tr("table.older", { count = count - #shown }), width))
  end

  for _, flow in shown do
    local cells: { rows.Cell } = {
      { words = flow.method },
      { words = if isShort then flow.path else flow.host .. flow.path },
      { words = text.status(flow), color = text.color(flow) },
      { words = text.duration(flow.duration) },
    }

    table.insert(
      items,
      rows.row(`flow{flow.number}`, columns, cells, own.chosen == flow.number, function()
        own.onPick(flow.number)
      end)
    )
  end

  return ui.column({ key = "table", width = width, align = "stretch" }, {
    rows.heading(columns),
    rows.list("rows", width, most - rows.headingHeight(), items, true),
  })
end

return table.freeze(M)
