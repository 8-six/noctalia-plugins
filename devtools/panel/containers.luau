--!strict
-- The page of the containers: a table of them, and under it the log of the one that is open with what to do with it.

local containers = require("../lib/containers.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local pretty = require("../lib/pretty.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local STATE, PORTS = 116, 76
local LIST_SHARE = 0.45 -- of the height, while one is open
local LEAST_LOG = 90
local MOST_LINES = 240 -- the host draws 256 children
local FILTERED = 10 -- so many containers get a field to find one
local MOST_PORTS = 2

local M = {}

-- The newest lines of the log, for kit.code.
function M.lines(content: string): { pretty.Line }
  local lines: { pretty.Line } = {}

  for line in string.gmatch(content, "[^\n]+") do
    table.insert(lines, { indent = 0, text = line, kind = "text" } :: pretty.Line)
  end

  return table.move(lines, math.max(1, #lines - MOST_LINES + 1), #lines, 1, {})
end

local function stateOf(own: containers.Container): rows.Cell
  if own.state == "running" then
    return { words = if own.since then text.since(own.since) else noctalia.tr("containers.running") }
  elseif own.code and own.code ~= 0 then
    return { words = noctalia.tr("containers.failed", { code = own.code }), color = "error" }
  end

  return { words = noctalia.tr(if own.state == "paused" then "containers.paused" else "containers.stopped") }
end

local function portsOf(own: containers.Container): string
  if own.state ~= "running" then
    return ""
  end

  local shown = table.concat(table.move(own.ports, 1, math.min(#own.ports, MOST_PORTS), 1, {}), ", ")

  return if #own.ports > MOST_PORTS then `{shown} +{#own.ports - MOST_PORTS}` else shown
end

local function useOf(own: containers.Container): string
  return if own.cpu and own.memory then `CPU {own.cpu}, {own.memory}` else ""
end

local function item(view: views.View, own: containers.Container, columns: { rows.Column }): rows.Item
  local isChosen = view.state.container == own.id

  return rows.row(
    `container:{own.id}`,
    columns,
    { { words = own.name }, stateOf(own), { words = portsOf(own) } },
    isChosen,
    function()
      view.update(function(state)
        state.container, state.log = if isChosen then nil else own.id, {}
      end)
      view.send("log", if isChosen then nil else own.id)
    end
  )
end

local function actions(view: views.View, own: containers.Container): UiNode
  local buttons: { UiNode } = {}

  local function add(key: string, onClick: () -> ())
    table.insert(
      buttons,
      kit.button({
        key = key,
        text = noctalia.tr(`containers.{key}`),
        isEnabled = view.session.acting == nil,
        onClick = onClick,
      })
    )
  end

  local function act(action: string): () -> ()
    return function()
      view.send("act", `{action} {own.id}`)
    end
  end

  if own.state == "running" then
    add("terminal", function()
      view.send("enter", own.id)
    end)
    add("restart", act("restart"))
    add("stop", act("stop"))
  else
    add("start", act("start"))
  end

  local words = if view.session.acting then noctalia.tr("containers.acting") else useOf(own)
  table.insert(buttons, kit.space())
  table.insert(buttons, label.quiet(words, { key = "use", maxWidth = view.width * 0.4 }))

  return kit.row("actions", buttons)
end

local function logOf(view: views.View, own: containers.Container, most: number): views.Part
  local taken = style.text(style.TYPE.header) + style.CONTROL.sm + 2 * style.SPACE.sm
  local code = kit.code(`log{own.id}`, view.state.log, view.width, math.max(LEAST_LOG, most - taken))
  local scroll = (code.children :: { UiNode })[1]
  scroll.props.stickToBottom = true

  return {
    key = "log",
    children = { kit.title(own.name, view.width, own.image), code, actions(view, own) },
    gap = style.SPACE.sm,
  }
end

local function filter(view: views.View): UiNode
  return ui.input({
    key = "filter",
    value = view.state.containerFilter,
    placeholder = noctalia.tr("containers.filter"),
    controlSize = "sm",
    onChange = function(typed)
      view.update(function(state)
        state.containerFilter = typed
      end)
    end,
  })
end

local function itemsOf(view: views.View, all: containers.Containers, columns: { rows.Column }): { rows.Item }
  local items: { rows.Item } = {}

  for _, own in all.list do
    if containers.matches(own, view.state.containerFilter) then
      table.insert(items, item(view, own, columns))
    end
  end

  if #items == 0 then
    items[1] = rows.words("none", noctalia.tr("containers.none"), view.width)
  end

  -- The other engine may not let this user in.
  if all.problem then
    table.insert(items, rows.words("problem", all.problem, view.width, "error"))
  end

  return items
end

local function listOf(view: views.View, all: containers.Containers, most: number): (views.Part, number)
  local columns = rows.fit({
    { width = 0, name = noctalia.tr("containers.head.name") },
    { width = STATE, name = noctalia.tr("containers.head.state"), isQuiet = true },
    { width = PORTS, name = noctalia.tr("containers.head.ports"), isMono = true, isQuiet = true },
  }, view.width)
  local items = itemsOf(view, all, columns)
  local children: { UiNode } = {}
  local taken = rows.headingHeight()

  if #all.list > FILTERED then
    children[1] = filter(view)
    taken += style.CONTROL.sm + style.SPACE.sm
  end

  local list = math.min(rows.heightOf(items), most - taken)
  table.insert(
    children,
    ui.column({ key = "table", width = view.width, align = "stretch" }, {
      rows.heading(columns),
      rows.list("rows", view.width, list, items),
    })
  )

  return { key = "containers", children = children, gap = style.SPACE.sm }, taken + list
end

local function nothing(all: containers.Containers?): string?
  if all == nil then
    return noctalia.tr("containers.looking")
  elseif #all.engines == 0 then
    return all.problem or noctalia.tr("containers.no_engine")
  end

  return if #all.list == 0 then noctalia.tr("containers.empty") else nil
end

function M.draw(view: views.View): { views.Part }
  local all = view.session.containers
  local words = nothing(all)

  if words or all == nil then
    return { { key = "none", children = { kit.note("words", words or "", view.width) } } }
  end

  local open = containers.find(all, view.state.container)
  local first, taken = listOf(view, all, if open then view.height * LIST_SHARE // 1 else view.height)

  return if open then { first, logOf(view, open, view.height - taken - view.between) } else { first }
end

return table.freeze(M)
