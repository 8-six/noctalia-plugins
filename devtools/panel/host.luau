--!strict
-- The page of a host: whether it answers, the way to it, its ports, its names, its certificate and whose network it is.

local hosts = require("../lib/hosts.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local GRAPH, BAR, THICK, LINE = 72, 90, 6, 2
local NUMBER, TIME = 22, 64
local SOON = 21 -- days
local MOST_RECORDS = 10

local M = {}

local function look(view: views.View)
  if hosts.target(view.state.host) then
    view.send("host", view.state.host)
  end
end

local function top(view: views.View): UiNode
  local host = view.session.host

  return kit.row("top", {
    ui.input({
      key = "host",
      value = view.state.host,
      placeholder = "loja.example.com",
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        view.state.host = typed
      end,
      onSubmit = function(typed)
        view.state.host = typed
        look(view)
      end,
    }),
    kit.button({
      key = "look",
      glyph = "search",
      text = noctalia.tr(if host and host.isBusy then "host.looking" else "host.look"),
      variant = "primary",
      onClick = function()
        look(view)
      end,
    }),
  })
end

local function card(
  key: string,
  name: string,
  ending: string,
  width: number,
  children: { UiNode },
  color: string?
): UiNode
  local all = { title.draw(name, { label.quiet(ending, { key = "ending", color = color, maxWidth = width / 2 }) }) }
  local node = style.card(key, table.move(children, 1, #children, 2, all), style.GAP.icon)
  node.props.width = width

  return node
end

-- What a part shows before it is there, and when there is nothing.
local function waiting(host: hosts.Host, width: number): UiNode
  return label.quiet(noctalia.tr(if host.isBusy then "host.waiting" else "host.nothing"), {
    key = "waiting",
    maxWidth = width,
  })
end

local function answers(host: hosts.Host, width: number): UiNode
  local room = style.inside(width)
  local usual = hosts.median(host.pings)

  if host.problem then
    return card("answers", noctalia.tr("host.unknown"), "", width, {
      label.quiet(host.problem, { key = "problem", color = "error", maxWidth = room, maxLines = 2 }),
    })
  elseif usual == nil then
    return card("answers", noctalia.tr("host.answers"), "", width, { waiting(host, room) })
  end

  local ending = noctalia.tr("host.loss", { time = text.duration(math.round(usual)), loss = hosts.loss(host) })
  local children: { UiNode } = {}

  if #host.pings > 1 then
    table.insert(
      children,
      ui.graph({
        key = "graph",
        width = room,
        height = GRAPH,
        values = hosts.curve(host.pings),
        color = "primary",
        lineWidth = LINE,
        fillOpacity = 0.12,
      })
    )
  end

  table.insert(
    children,
    label.quiet(noctalia.tr(if host.way == "tcp" then "host.by_tcp" else "host.by_icmp"), {
      key = "way",
      fontSize = style.TYPE.mini,
      maxWidth = room,
    })
  )

  return card("answers", noctalia.tr("host.answers"), ending, width, children, style.ON)
end

local function hopRow(hop: hosts.Hop, slowest: number, width: number): UiNode
  local number, time = style.text(NUMBER), style.text(TIME)
  local bar = if style.isTextLarge() then 0 else BAR
  local address = width - number - time - bar - 3 * style.GAP.icon

  return ui.row({ key = `hop{hop.number}`, width = width, gap = style.GAP.icon, align = "center" }, {
    label.cell(number, "start", label.quiet(tostring(hop.number))),
    label.cell(
      address,
      "start",
      if hop.address == ""
        then label.quiet(noctalia.tr("host.silent"))
        else label.value(hop.address, { fontFamily = style.FONT, fontSize = style.TYPE.dense })
    ),
    ui.row({ key = "bar", width = bar, align = "center" }, {
      ui.box({
        key = "time",
        width = math.max(LINE, (hop.ms or 0) / slowest * bar),
        height = THICK,
        radius = style.round(THICK),
        fill = "primary",
        visible = hop.ms ~= nil and bar > 0,
      }),
    }),
    label.cell(time, "end", label.quiet(if hop.ms then text.duration(math.round(hop.ms)) else "–")),
  })
end

local function path(host: hosts.Host, width: number): UiNode
  local room = style.inside(width)
  local own = host.path

  if own == nil or #own.hops == 0 then
    return card("path", noctalia.tr("host.path"), "", width, { waiting(host, room) })
  end

  local slowest = 1

  for _, hop in own.hops do
    slowest = math.max(slowest, hop.ms or 0)
  end

  local rows: { UiNode } = {}

  for i, hop in own.hops do
    rows[i] = hopRow(hop, slowest, room)
  end

  if not own.isWhole then
    table.insert(rows, label.quiet(noctalia.tr("host.hidden"), { key = "hidden", maxWidth = room, maxLines = 2 }))
  end

  return card("path", noctalia.tr("host.path"), noctalia.trp("host.hops", #own.hops), width, rows)
end

local function ports(host: hosts.Host, width: number): UiNode
  local children: { UiNode } = {}
  local open = 0

  for i, port in host.ports do
    open += if port.isOpen then 1 else 0
    children[i] = label.value(tostring(port.number), {
      key = `port{port.number}`,
      fontFamily = style.FONT,
      fontWeight = if port.isOpen then "semibold" else nil,
      color = if port.isOpen then style.ON else "on_surface_variant",
    })
  end

  return card(
    "ports",
    noctalia.tr("host.ports"),
    if #children > 0 then noctalia.trp("host.open", open) else "",
    width,
    {
      if #children == 0
        then waiting(host, style.inside(width))
        else ui.row({ key = "list", gap = style.GAP.card, align = "center" }, children),
    }
  )
end

local function compared(host: hosts.Host, width: number): { UiNode }
  local rows: { UiNode } = {}
  local all = host.compared or {}

  for i, answer in all do
    local first = answer.addresses[1] or "–"
    local more = if #answer.addresses > 1 then ` +{#answer.addresses - 1}` else ""
    local color = if hosts.agrees(all, answer) then nil else "secondary"
    rows[i] = kit.pair(answer.server, first .. more, width, color)
  end

  return rows
end

local function names(view: views.View, host: hosts.Host, width: number): UiNode
  local room = style.inside(width)
  local dns = host.dns
  local rows: { UiNode } = {}

  for i, record in if dns then dns.records else {} do
    if i <= MOST_RECORDS then
      local row = kit.pair(record.kind, record.value, room)
      row.props.key = `record{i}`
      table.insert(rows, row)
    end
  end

  if #rows == 0 then
    table.insert(rows, waiting(host, room))
  end

  if host.compared then
    table.insert(rows, ui.separator({ key = "line" }))
    table.insert(rows, ui.column({ key = "compared", gap = style.GAP.icon }, compared(host, room)))
  elseif dns and #dns.records > 0 then
    table.insert(
      rows,
      kit.row("actions", {
        kit.space(),
        kit.button({
          key = "compare",
          text = noctalia.tr("host.compare"),
          tooltip = noctalia.tr("host.compare_detail"),
          onClick = function()
            view.send("resolve")
          end,
        }),
      })
    )
  end

  return card("names", "DNS", if dns and dns.server ~= "" then `{dns.ms} ms · {dns.server}` else "", width, rows)
end

local function certificate(host: hosts.Host, width: number): UiNode
  local own = host.certificate
  local room = style.inside(width)
  local name = noctalia.tr("host.certificate.title")

  if own == nil then
    return card("certificate", name, "", width, { waiting(host, room) })
  end

  local days = hosts.days(own, noctalia.nowMs())
  local isBad = days < 0 or own.problem ~= ""
  local color = if isBad then "error" elseif days < SOON then "secondary" else style.ON
  local version = if own.protocol == "h2" then `{own.version} · HTTP/2` else own.version
  local rows = {
    kit.pair(noctalia.tr("host.certificate.name"), own.name, room),
    kit.pair(noctalia.tr("host.certificate.issuer"), own.issuer, room),
    kit.pair(noctalia.tr("host.certificate.version"), version, room),
  }

  if own.problem ~= "" then
    table.insert(rows, label.quiet(own.problem, { key = "problem", color = "error", maxWidth = room, maxLines = 2 }))
  end

  local ending = if days < 0 then noctalia.tr("host.certificate.over") else noctalia.trp("time.days", days)

  return card("certificate", name, ending, width, rows, color)
end

local function owner(host: hosts.Host, width: number): UiNode?
  local own = host.owner
  local room = style.inside(width)

  if own == nil then
    return nil
  end

  return card("owner", noctalia.tr("host.owner.title"), own.country, width, {
    kit.pair(noctalia.tr("host.owner.name"), own.name, room),
    kit.pair(noctalia.tr("host.owner.network"), `{own.network} · {own.range}`, room),
  })
end

function M.draw(view: views.View): UiNode
  local host = view.session.host
  local head = style.CONTROL.sm + style.GAP.block
  local height = view.height - head

  if host == nil then
    return ui.column({ key = "host", width = view.width, gap = style.GAP.block, align = "stretch" }, {
      top(view),
      kit.empty("world-search", noctalia.tr("host.empty"), noctalia.tr("host.empty_detail"), view.width, height),
    })
  end

  local width = kit.scrolled(view.width)
  local half = (width - style.GAP.block) // 2
  local right: { UiNode } = { names(view, host, half), certificate(host, half) }
  table.insert(right, owner(host, half) :: any)

  return ui.column({ key = "host", width = view.width, gap = style.GAP.block, align = "start" }, {
    ui.column({ key = "head", width = view.width, align = "stretch" }, { top(view) }),
    kit.scroll("parts", view.width, height, 0, {
      ui.row({ key = "columns", gap = style.GAP.block, align = "start" }, {
        ui.column({ key = "left", gap = style.GAP.block, align = "stretch" }, {
          answers(host, half),
          path(host, half),
          ports(host, half),
        }),
        ui.column({ key = "right", gap = style.GAP.block, align = "stretch" }, right),
      }),
    }),
  })
end

return table.freeze(M)
