--!strict
-- The page of this computer: its addresses, the ports that are open, and who talks to whom.

local computers = require("../lib/computer.luau")
local containers = require("../lib/containers.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local TILES, LEFT = 3, 0.58
local GLYPH = 20
local ROW, PADDING, RADIUS = 28, 6, 6
local NUMBER, REACH = 46, 86
local GIGABIT = 1000
local CHOSEN = "primary/0.14"

local M = {}

local function tile(key: string, glyph: string, name: string, detail: string, width: number): UiNode
  local room = style.inside(width)
  local node = style.card(key, {
    ui.row({ key = "top", gap = style.GAP.block, align = "center" }, {
      ui.glyph({ key = "glyph", name = glyph, size = GLYPH, color = "primary" }),
      ui.column({ key = "words", gap = style.GAP.mark, align = "start" }, {
        label.value(name, { key = "name", fontWeight = "semibold", maxWidth = room - GLYPH - style.GAP.block }),
        label.quiet(detail, { key = "detail", maxWidth = room - GLYPH - style.GAP.block }),
      }),
    }),
  })
  node.props.minWidth, node.props.flexGrow = width, 1

  return node
end

local function speedOf(interface: computers.Interface): string
  local speed = interface.speed

  if speed == nil then
    return interface.name
  end

  return `{interface.name} · {if speed >= GIGABIT then `{speed / GIGABIT} Gb/s` else `{speed} Mb/s`}`
end

local function tiles(view: views.View, computer: computers.Computer, width: number): UiNode
  local own = (width - (TILES - 1) * style.GAP.block) // TILES
  local main = computer.interfaces[1]
  local address = view.session.address or noctalia.tr("computer.unknown")
  local server = computer.servers[1] or noctalia.tr("computer.unknown")

  return ui.row({ key = "tiles", gap = style.GAP.block, align = "stretch" }, {
    tile("outside", "world", address, noctalia.tr("computer.outside"), own),
    tile(
      "inside",
      "network",
      if main then main.address else noctalia.tr("computer.offline"),
      if main then speedOf(main) else "",
      own
    ),
    tile("names", "server-2", server, noctalia.tr("computer.servers"), own),
  })
end

local function idOf(port: computers.Port): string
  return `{port.protocol} {port.number} {port.pid}`
end

local function programName(port: computers.Port): string
  return if port.program == "" then noctalia.tr("computer.other") else port.program
end

local function actions(view: views.View, port: computers.Port): UiNode
  local address = `localhost:{port.number}`
  local buttons: { UiNode } = {}

  if port.protocol == "tcp" then
    table.insert(
      buttons,
      kit.button({
        key = "open",
        glyph = "external-link",
        text = noctalia.tr("computer.open"),
        onClick = function()
          noctalia.runAsync({ "xdg-open", `http://{address}` })
        end,
      })
    )
  end

  table.insert(
    buttons,
    kit.button({
      key = "copy",
      glyph = "copy",
      text = if style.isTextLarge() then nil else noctalia.tr("computer.copy"),
      tooltip = noctalia.tr("computer.copy"),
      onClick = function()
        noctalia.copyToClipboard(address, "text/plain")
      end,
    })
  )

  if port.pid ~= "" then
    table.insert(
      buttons,
      kit.button({
        key = "end",
        glyph = "x",
        text = noctalia.tr(if view.state.isEnding then "computer.sure" else "computer.end"),
        variant = if view.state.isEnding then "destructive" else "outline",
        onClick = function()
          if view.state.isEnding then
            view.send("finish", `{port.pid} {port.program}`)
          end

          view.update(function(state)
            state.isEnding = not state.isEnding
          end)
        end,
      })
    )
  end

  return ui.row({ key = "actions", paddingH = PADDING, gap = style.GAP.icon, align = "center" }, buttons)
end

-- `holders` has the names of the containers by their ports.
local function portRow(view: views.View, port: computers.Port, width: number, holders: { [number]: string }): UiNode
  local id = idOf(port)
  local isChosen = view.state.port == id
  local reach, number = style.text(REACH), style.text(NUMBER)
  local words = width - 2 * PADDING - number - reach - 2 * style.GAP.icon
  local container = if port.protocol == "tcp" then holders[port.number] else nil
  local detail = container or port.detail
  local program = if container and port.program == "" then noctalia.tr("computer.container") else programName(port)
  local name = if detail == "" then program else `{program} · {detail}`

  return lit.on(
    `port:{id}`,
    ui.row({
      key = `row{id}`,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isChosen then CHOSEN else nil,
      align = "center",
      onClick = function()
        view.update(function(state)
          state.port, state.isEnding = if isChosen then nil else id, false
        end)
      end,
    }, {
      label.cell(
        number,
        "start",
        label.value(tostring(port.number), {
          fontFamily = style.FONT,
          fontWeight = "semibold",
          color = if port.protocol == "tcp" then "primary" else "on_surface_variant",
        })
      ),
      label.cell(words, "start", label.value(name)),
      label.cell(
        reach,
        "end",
        label.quiet(
          noctalia.tr(if port.isReachable then "computer.reachable" else "computer.local"),
          { color = if port.isReachable then "secondary" else nil }
        )
      ),
    })
  )
end

local function ports(view: views.View, computer: computers.Computer, width: number, height: number): UiNode
  local room = style.inside(width)
  local inner = kit.scrolled(room)
  local rows: { UiNode } = {}

  local holders = containers.byPort(view.session.containers)

  for _, port in computer.ports do
    table.insert(rows, portRow(view, port, inner, holders))

    if view.state.port == idOf(port) then
      table.insert(rows, actions(view, port))
    end
  end

  if #rows == 0 then
    rows[1] = label.quiet(noctalia.tr("computer.no_ports"), { key = "none" })
  end

  local node = style.card("ports", {
    title.draw(noctalia.tr("computer.ports"), { label.quiet(tostring(#computer.ports), { key = "count" }) }),
    ui.column({ key = "list", flexGrow = 1, align = "stretch" }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "stretch" }, rows),
    }),
  }, style.GAP.icon)
  node.props.width, node.props.height = width, height

  return node
end

local function talkerRow(view: views.View, talker: computers.Talker, width: number): UiNode
  local isChosen = view.state.talker == talker.program
  local count = style.text(NUMBER)

  return lit.on(
    `talker:{talker.program}`,
    ui.row({
      key = `talker{talker.program}`,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isChosen then CHOSEN else nil,
      align = "center",
      onClick = function()
        view.update(function(state)
          state.talker = if isChosen then nil else talker.program
        end)
      end,
    }, {
      label.cell(
        width - 2 * PADDING - count - style.GAP.icon,
        "start",
        label.value(if talker.program == "" then noctalia.tr("computer.other") else talker.program)
      ),
      label.cell(count, "end", label.quiet(tostring(talker.count))),
    })
  )
end

local function connections(view: views.View, computer: computers.Computer, width: number, height: number): UiNode
  local inner = kit.scrolled(style.inside(width))
  local rows: { UiNode } = {}

  for _, talker in computer.talkers do
    table.insert(rows, talkerRow(view, talker, inner))

    for _, remote in if view.state.talker == talker.program then talker.remotes else {} do
      table.insert(rows, kit.pair(remote.address, tostring(remote.count), inner))
    end
  end

  if #rows == 0 then
    rows[1] = label.quiet(noctalia.tr("computer.no_connections"), { key = "none" })
  end

  local node = style.card("connections", {
    title.draw(noctalia.tr("computer.connections"), { label.quiet(tostring(computer.count), { key = "count" }) }),
    ui.column({ key = "list", flexGrow = 1, align = "stretch" }, {
      ui.scroll({ key = "scroll", flexGrow = 1, gap = style.GAP.mark, align = "stretch" }, rows),
    }),
  }, style.GAP.icon)
  node.props.width, node.props.height = width, height

  return node
end

-- The other addresses, and what stands between this computer and the internet.
local function network(computer: computers.Computer, width: number): (UiNode, number)
  local room = style.inside(width)
  local rows: { UiNode } = { title.draw(noctalia.tr("computer.interfaces")) }

  for _, interface in computer.interfaces do
    table.insert(rows, kit.pair(interface.name, interface.address, room))
  end

  if computer.gateway then
    table.insert(rows, kit.pair(noctalia.tr("computer.gateway"), computer.gateway, room))
  end

  if #rows == 1 then
    table.insert(rows, label.quiet(noctalia.tr("computer.offline"), { key = "none" }))
  end

  local height = #rows * (style.text(ROW) - style.GAP.icon) + 2 * style.GAP.card
  local node = style.card("network", rows, style.GAP.icon)
  node.props.width, node.props.height = width, height

  return node, height
end

function M.draw(view: views.View): UiNode
  local computer = view.session.computer
  local gap = style.GAP.block

  if computer == nil then
    return kit.empty("device-desktop", noctalia.tr("pages.computer"), "", view.width, view.height)
  end

  local top = tiles(view, computer, view.width)
  local tall = style.text(GLYPH * 2) + 2 * style.GAP.card
  top.props.height = tall
  local left = (view.width - gap) * LEFT // 1
  local right = view.width - gap - left
  local rest = view.height - tall - gap
  local below, taken = network(computer, right)

  return ui.column({ key = "computer", width = view.width, gap = gap, align = "stretch" }, {
    top,
    ui.row({ key = "lists", gap = gap, align = "start" }, {
      ports(view, computer, left, rest),
      ui.column({ key = "right", width = right, gap = gap, align = "stretch" }, {
        connections(view, computer, right, rest - taken - gap),
        below,
      }),
    }),
  })
end

return table.freeze(M)
