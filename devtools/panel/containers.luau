--!strict
-- The page of the containers: a list of them, and under it the log of the one that is open with what to do with it.

local containers = require("../lib/containers.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local pretty = require("../lib/pretty.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

type Columns = { name: number, image: number, state: number, ports: number, use: number }

local ROW, PADDING, RADIUS, DOT = 28, 6, 6, 8
local PORTS, USE = 84, 124
local NAME, IMAGE = 0.32, 0.38 -- of what the ports and the use leave
local LOG = 0.52 -- of the height, while one is open
local FILTER = 170
local MOST_PORTS = 2
local CHOSEN = "primary/0.14"

local M = {}

-- What the file of the log has, for kit.code.
function M.lines(content: string): { pretty.Line }
  local lines: { pretty.Line } = {}

  for line in string.gmatch(content, "[^\n]+") do
    table.insert(lines, { indent = 0, text = line, kind = "text" } :: pretty.Line)
  end

  return lines
end

local function columnsOf(width: number): Columns
  -- Large text leaves the list no room for what it uses, which the open one tells.
  local use = if style.isTextLarge() then 0 else USE
  local ports = style.text(PORTS)
  local rest = width - 2 * PADDING - DOT - 5 * style.GAP.icon - use - ports
  local name, image = rest * NAME // 1, rest * IMAGE // 1

  return { name = name, image = image, state = rest - name - image, ports = ports, use = use }
end

local function colorOf(own: containers.Container): string
  if own.state == "running" then
    return style.ON
  end

  return if own.code and own.code ~= 0 then "error" else "on_surface_variant"
end

local function stateOf(own: containers.Container): string
  local since = if own.since then text.since(own.since) else ""

  if own.state == "running" then
    return since
  elseif own.code and own.code ~= 0 then
    return noctalia.tr("containers.failed", { code = own.code })
  end

  return noctalia.tr(if own.state == "paused" then "containers.paused" else "containers.stopped_one")
end

local function portsOf(own: containers.Container): string
  if #own.ports == 0 or own.state ~= "running" then
    return "–"
  end

  local shown = table.concat(table.move(own.ports, 1, math.min(#own.ports, MOST_PORTS), 1, {}), ", ")

  return if #own.ports > MOST_PORTS then `{shown} +{#own.ports - MOST_PORTS}` else shown
end

local function useOf(own: containers.Container): string
  return if own.cpu and own.memory then `{own.cpu} · {own.memory}` else "–"
end

local function row(view: views.View, own: containers.Container, columns: Columns): UiNode
  local isChosen = view.state.container == own.id
  local children = {
    ui.box({ key = "dot", width = DOT, height = DOT, radius = style.round(DOT), fill = colorOf(own) }),
    label.cell(columns.name, "start", label.value(own.name, { fontWeight = "semibold" })),
    label.cell(
      columns.image,
      "start",
      label.quiet(own.image, { fontFamily = style.FONT, fontSize = style.TYPE.dense })
    ),
    label.cell(columns.state, "start", label.quiet(stateOf(own))),
    label.cell(
      columns.ports,
      "start",
      label.value(portsOf(own), { fontFamily = style.FONT, fontSize = style.TYPE.dense })
    ),
  }

  if columns.use > 0 then
    table.insert(children, label.cell(columns.use, "end", label.quiet(useOf(own))))
  end

  return lit.on(
    `container:{own.id}`,
    ui.row({
      key = own.id,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isChosen then CHOSEN else nil,
      align = "center",
      onClick = function()
        view.update(function(state)
          state.container, state.log = if isChosen then nil else own.id, {}
        end)
        view.send("log", if isChosen then nil else own.id)
      end,
    }, children)
  )
end

local function top(view: views.View, all: containers.Containers): UiNode
  local children: { UiNode } = {}

  for i, group in containers.GROUPS do
    local count = 0

    for _, own in all.list do
      count += if containers.isIn(own, group, "") then 1 else 0
    end

    children[i] = kit.choice(
      group,
      `{noctalia.tr(`containers.{group}`)} {count}`,
      view.state.containerGroup == group,
      function()
        view.update(function(state)
          state.containerGroup = group
        end)
      end
    )
  end

  table.insert(children, kit.space())
  table.insert(
    children,
    ui.input({
      key = "filter",
      width = FILTER,
      value = view.state.containerFilter,
      placeholder = noctalia.tr("containers.filter"),
      controlSize = "sm",
      onChange = function(typed)
        view.update(function(state)
          state.containerFilter = typed
        end)
      end,
    })
  )

  return kit.row("top", children)
end

local function actions(view: views.View, own: containers.Container): UiNode
  local buttons: { UiNode } = {}

  local function add(key: string, glyph: string, onClick: () -> ())
    table.insert(
      buttons,
      kit.button({
        key = key,
        glyph = glyph,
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
    add("terminal", "terminal-2", function()
      view.send("enter", own.id)
    end)
    add("restart", "refresh", act("restart"))
    add("stop", "player-stop", act("stop"))
  else
    add("start", "player-play", act("start"))
  end

  local words = if view.session.acting then noctalia.tr("containers.acting") else useOf(own)
  table.insert(buttons, kit.space())
  table.insert(buttons, label.quiet(words, { key = "use", maxWidth = view.width / 3 }))

  return kit.row("actions", buttons)
end

local function logOf(view: views.View, own: containers.Container, height: number): UiNode
  local width = style.inside(view.width)
  local lines = view.state.log
  local head = style.text(style.TYPE.title) + style.GAP.block
  local room = height - 2 * style.GAP.card - head - style.CONTROL.sm - 2 * style.GAP.icon
  local code = kit.code(`log{own.id}`, lines, width, room)
  local scroll = (code.children :: { UiNode })[1]
  scroll.props.stickToBottom = true

  local ending = `{own.image} · {string.upper(string.sub(own.engine, 1, 1))}{string.sub(own.engine, 2)}`
  local node = style.card("log", {
    ui.column({ key = "head", height = head, align = "stretch", justify = "center" }, {
      title.draw(own.name, { label.quiet(ending, { key = "image", maxWidth = width * 0.6 }) }),
    }),
    if #lines > 0
      then code
      else ui.column({ key = "nothing", height = room, justify = "center", align = "center" }, {
        label.quiet(noctalia.tr("containers.no_log"), { key = "words" }),
      }),
    actions(view, own),
  }, style.GAP.icon)
  node.props.width, node.props.height = view.width, height

  return node
end

local function listOf(view: views.View, all: containers.Containers, height: number): UiNode
  local columns = columnsOf(kit.scrolled(style.inside(view.width)))
  local rows: { UiNode } = {}

  for _, own in all.list do
    if containers.isIn(own, view.state.containerGroup, view.state.containerFilter) then
      table.insert(rows, row(view, own, columns))
    end
  end

  if #rows == 0 then
    rows[1] = label.quiet(noctalia.tr("containers.none"), { key = "none" })
  end

  -- The other engine may not let this user in.
  if all.problem then
    table.insert(rows, label.quiet(all.problem, { key = "problem", maxWidth = style.inside(view.width), maxLines = 2 }))
  end

  local node = style.card("list", {
    ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "stretch" }, rows),
  })
  node.props.width, node.props.height = view.width, height

  return node
end

function M.draw(view: views.View): UiNode
  local all = view.session.containers

  if all == nil then
    return kit.empty("box", noctalia.tr("containers.looking"), "", view.width, view.height)
  elseif #all.engines == 0 then
    return kit.empty(
      "box",
      noctalia.tr(if all.problem then "containers.refused" else "containers.no_engine"),
      all.problem or noctalia.tr("containers.no_engine_detail"),
      view.width,
      view.height
    )
  elseif #all.list == 0 then
    return kit.empty(
      "box",
      noctalia.tr("containers.empty"),
      noctalia.tr("containers.empty_detail"),
      view.width,
      view.height
    )
  end

  local open = containers.find(all, view.state.container)
  local rest = view.height - style.CONTROL.sm - style.GAP.block
  local below = if open then rest * LOG // 1 else 0
  local children = { top(view, all), listOf(view, all, if open then rest - below - style.GAP.block else rest) }

  if open then
    table.insert(children, logOf(view, open, below))
  end

  return ui.column({ key = "containers", width = view.width, gap = style.GAP.block, align = "stretch" }, children)
end

return table.freeze(M)
