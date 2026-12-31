--!strict
-- The captured requests as a table. In a narrow panel only what it takes to find one.

local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

-- Without them, a click shows the request.
export type Choice = { chosen: string?, onPick: (number: string) -> () }
type Columns = { method: number, status: number, path: number, kind: number, size: number, time: number, bar: number }

local MOST = 60 -- rows; the rest is found with the filter
local HEIGHT, PADDING, RADIUS = 26, 6, 6
local METHOD, STATUS, KIND, SIZE, TIME, BAR = 54, 36, 54, 66, 62, 140
local GAP = 8
local NARROW, LEAST_PATH = 500, 160
local BAR_HEIGHT = 6
local CHOSEN = "primary/0.14"

local M = {}

local function columnsOf(width: number): Columns
  local isNarrow = width < NARROW
  local columns: Columns = {
    method = style.text(METHOD),
    status = style.text(STATUS),
    path = 0,
    kind = if isNarrow then 0 else style.text(KIND),
    size = if isNarrow then 0 else style.text(SIZE),
    time = style.text(TIME),
    bar = if isNarrow then 0 else BAR,
  }
  local gaps = if isNarrow then 3 else 6
  columns.path = width
    - 2 * PADDING
    - gaps * GAP
    - columns.method
    - columns.status
    - columns.kind
    - columns.size
    - columns.time
    - columns.bar

  -- Large text leaves the address no room: it says more than the bars.
  if not isNarrow and columns.path < LEAST_PATH then
    columns.path += columns.bar + GAP
    columns.bar = 0
  end

  return columns
end

local function code(words: string, color: string?): UiNode
  return label.value(words, { fontFamily = style.FONT, fontSize = style.TYPE.dense, color = color })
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

local function bar(place: flows.Bar, width: number, color: string): UiNode
  return ui.row({ key = "bar", width = width, align = "center" }, {
    ui.box({
      key = "time",
      width = math.max(2, place.width * width),
      height = BAR_HEIGHT,
      radius = style.round(BAR_HEIGHT),
      fill = color,
      translateX = place.left * width,
    }),
  })
end

local function showing(view: views.View): Choice
  return {
    chosen = view.state.number,
    onPick = function(number)
      view.update(function(state)
        state.number, state.isCopying = number, false
      end)
      view.send("detail", number)
    end,
  }
end

local function row(choice: Choice, flow: flows.Flow, place: flows.Bar, columns: Columns, isShort: boolean): UiNode
  local color = style.statusColor(flow.status, flows.hasFailed(flow))
  local path = if isShort then flow.path else flow.host .. flow.path
  local children: { UiNode } = {
    label.cell(columns.method, "start", code(flow.method, if flow.method == "GET" then nil else "primary")),
    label.cell(columns.status, "start", code(tostring(flow.status or (if flow.problem then "×" else "…")), color)),
    label.cell(columns.path, "start", code(path)),
  }

  if columns.kind > 0 then
    table.insert(children, label.cell(columns.kind, "start", label.quiet(flow.kind)))
    table.insert(children, label.cell(columns.size, "end", label.quiet(text.size(flow.size))))
  end

  table.insert(children, label.cell(columns.time, "end", label.quiet(text.duration(flow.duration))))

  if columns.bar > 0 then
    table.insert(children, bar(place, columns.bar, color))
  end

  local id = `flow{flow.number}`

  return lit.on(
    id,
    ui.row({
      key = id,
      height = style.text(HEIGHT),
      paddingH = PADDING,
      gap = GAP,
      radius = style.softened(RADIUS),
      fill = if choice.chosen == flow.number then CHOSEN else nil,
      align = "center",
      onClick = function()
        choice.onPick(flow.number)
      end,
    }, children)
  )
end

local function heading(columns: Columns): UiNode
  local function name(key: string): UiNode
    return label.quiet(noctalia.tr(`table.{key}`))
  end

  local children: { UiNode } = {
    label.cell(columns.method, "start", name("method")),
    label.cell(columns.status, "start", name("status")),
    label.cell(columns.path, "start", name("path")),
    label.cell(columns.kind, "start", name("kind")),
    label.cell(columns.size, "end", name("size")),
    label.cell(columns.time, "end", name("time")),
  }

  if columns.bar > 0 then
    table.insert(children, label.cell(columns.bar, "start", name("bar")))
  end

  return ui.row({ key = "heading", paddingH = PADDING, gap = GAP, align = "center" }, children)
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

function M.draw(view: views.View, width: number, height: number, choice: Choice?): UiNode
  local own = choice or showing(view)
  local shown, count = flows.matching(view.flows, view.state.group, view.state.typed, nil, MOST)

  if #shown == 0 then
    return kit.empty(
      "broadcast",
      noctalia.tr(if #view.flows == 0 then "table.empty" else "table.none"),
      noctalia.tr(if #view.flows == 0 then "table.empty_detail" else "table.none_detail"),
      width,
      height
    )
  end

  local room = kit.scrolled(width)
  local columns = columnsOf(room)
  local places = flows.waterfall(shown)
  local isShort = sharesHost(shown)
  local rows: { UiNode } = {}

  if count > #shown then
    table.insert(rows, label.quiet(noctalia.tr("table.older", { count = count - #shown }), { key = "older" }))
  end

  for i, flow in shown do
    table.insert(rows, row(own, flow, places[i], columns, isShort))
  end

  local children: { UiNode } = {}
  local top = 0

  if columns.kind > 0 then
    top = style.text(HEIGHT)
    children[1] = ui.column({ key = "top", height = top, justify = "center" }, { heading(columns) })
  end

  local list = kit.scroll("rows", width, height - top, 0, rows)
  local scroll = (list.children :: { UiNode })[1]
  scroll.props.stickToBottom = true
  -- Under the heading, which rows would show through otherwise.
  list.props.translateY = if top > 0 then 0 else list.props.translateY
  table.insert(children, list)

  return ui.column({ key = "table", width = width, height = height, align = "start" }, children)
end

return table.freeze(M)
