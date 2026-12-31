--!strict
-- The page of a host: where it is and whether it answers, its certificate, its names, and the way to it.

local hosts = require("../lib/hosts.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local NAME = 84 -- of a fact
local SOON = 21 -- days
local BAR, THICK, LEAST = 72, 4, 2
local LEAST_LIST = 104
local ADDRESSES: { [string]: boolean? } = { A = true, AAAA = true }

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
      text = noctalia.tr(if host and host.isBusy then "host.looking" else "host.look"),
      variant = "primary",
      onClick = function()
        look(view)
      end,
    }),
  })
end

local function fact(key: string, value: string, detail: string?, color: string?): kit.Fact
  return { name = noctalia.tr(`host.{key}`), value = value, detail = detail, color = color }
end

local function addresses(host: hosts.Host): kit.Fact?
  local found: { string } = {}

  for _, record in if host.dns then host.dns.records else {} do
    if ADDRESSES[record.kind] then
      table.insert(found, record.value)
    end
  end

  if #found == 0 then
    return if host.address then fact("address", host.address) else nil
  end

  return fact("address", table.remove(found, 1) :: string, table.concat(found, ", "))
end

local function answer(host: hosts.Host): kit.Fact?
  local usual = hosts.median(host.pings)

  if usual == nil then
    return nil
  end

  local lost = hosts.loss(host)
  local words = { noctalia.tr(if host.way == "tcp" then "host.by_tcp" else "host.by_icmp") }

  if lost > 0 then
    table.insert(words, noctalia.tr("host.loss", { loss = lost }))
  end

  return fact("answers", text.duration(math.round(usual)), table.concat(words, ", "))
end

local function certificate(host: hosts.Host): { kit.Fact }
  local own = host.certificate

  if own == nil then
    return {}
  end

  local days = hosts.days(own, noctalia.nowMs())
  local ending = if days < 0
    then noctalia.tr("host.certificate.over")
    else noctalia.tr("host.certificate.ends", { time = noctalia.trp("time.days", days) })
  local color = if days < 0 or own.problem ~= "" then "error" elseif days < SOON then "secondary" else nil
  local facts = {
    fact("certificate.title", own.name, `{ending}, {own.issuer}`, color),
    fact("protocol", if own.protocol == "h2" then "HTTP/2" else "HTTP/1.1", own.version),
  }

  if own.problem ~= "" then
    table.insert(facts, 2, fact("certificate.problem", own.problem, nil, "error"))
  end

  return facts
end

local function ports(host: hosts.Host): kit.Fact?
  local open: { string }, closed: { string } = {}, {}

  for _, port in host.ports do
    table.insert(if port.isOpen then open else closed, tostring(port.number))
  end

  if #host.ports == 0 then
    return nil
  end

  local detail = if #closed > 0 then noctalia.tr("host.closed", { ports = table.concat(closed, ", ") }) else nil

  return fact("ports", if #open > 0 then table.concat(open, ", ") else noctalia.tr("host.none_open"), detail)
end

local function names(host: hosts.Host): { kit.Fact }
  local facts: { kit.Fact } = {}

  for _, record in if host.dns then host.dns.records else {} do
    if not ADDRESSES[record.kind] then
      table.insert(facts, { name = record.kind, value = record.value })
    end
  end

  return facts
end

local function factsOf(host: hosts.Host): { kit.Fact }
  local facts: { kit.Fact } = {}
  local owner = host.owner
  table.insert(facts, addresses(host) :: any)
  table.insert(facts, answer(host) :: any)

  if owner then
    table.insert(facts, fact("network", owner.name, `{owner.network}, {owner.country}`))
  end

  for _, own in certificate(host) do
    table.insert(facts, own)
  end

  table.insert(facts, ports(host) :: any)

  for _, own in names(host) do
    table.insert(facts, own)
  end

  return facts
end

-- The answers of other servers, or the button that asks them, and how high they are.
local function servers(view: views.View, host: hosts.Host): ({ UiNode }, number)
  local all = host.compared
  local dns = host.dns

  if dns == nil or #dns.records == 0 then
    return {}, 0
  end

  local children = {
    kit.title(
      "DNS",
      view.width,
      `{dns.server}, {dns.ms} ms`,
      if all
        then nil
        else {
          kit.button({
            key = "compare",
            text = noctalia.tr("host.compare"),
            tooltip = noctalia.tr("host.compare_detail"),
            onClick = function()
              view.send("resolve")
            end,
          }),
        }
    ),
  }

  if all then
    local facts: { kit.Fact } = {}

    for i, own in all do
      facts[i] = {
        name = own.server,
        value = if #own.addresses > 0 then table.concat(own.addresses, ", ") else noctalia.tr("host.nothing"),
        color = if hosts.agrees(all, own) then nil else "secondary",
      }
    end

    table.insert(children, kit.facts("servers", view.width, NAME, facts))
  end

  return children, style.CONTROL.sm + 2 * style.SPACE.sm + (if all then kit.factsHeight(#all) else 0)
end

local function hopItem(hop: hosts.Hop, slowest: number, columns: { rows.Column }, width: number): rows.Item
  local item = rows.row(`hop{hop.number}`, columns, {
    { words = tostring(hop.number) },
    if hop.address == ""
      then { words = noctalia.tr("host.silent"), color = "on_surface_variant" }
      else { words = hop.address },
    { words = if hop.ms then text.duration(math.round(hop.ms)) else "" },
  }, false)

  table.insert(
    item.node.children,
    ui.box({
      key = "bar",
      width = math.max(LEAST, (hop.ms or 0) / slowest * width),
      height = THICK,
      radius = style.round(THICK),
      fill = "on_surface_variant",
      visible = hop.ms ~= nil,
    })
  )

  return item
end

local function path(view: views.View, host: hosts.Host, most: number): views.Part?
  local own = host.path

  if own == nil or #own.hops == 0 then
    return nil
  end

  local slowest = 1

  for _, hop in own.hops do
    slowest = math.max(slowest, hop.ms or 0)
  end

  local columns = rows.fit({
    { width = 18, isMono = true, isQuiet = true },
    { width = 0, isMono = true },
    { width = 48, isEnd = true, isQuiet = true },
  }, view.width - BAR - style.SPACE.sm)
  local items: { rows.Item } = {}

  for i, hop in own.hops do
    items[i] = hopItem(hop, slowest, columns, BAR)
  end

  local detail = noctalia.trp("host.hops", #own.hops)

  if not own.isWhole then
    detail = `{detail}, {noctalia.tr("host.hidden")}`
  end

  return {
    key = "path",
    children = {
      kit.title(noctalia.tr("host.path"), view.width, detail),
      rows.list("hops", view.width, math.max(LEAST_LIST, most), items),
    },
    gap = style.GAP.icon,
  }
end

function M.draw(view: views.View): { views.Part }
  local host = view.session.host
  local children = { top(view) }
  local parts: { views.Part } = { { key = "host", children = children, gap = style.SPACE.sm } }

  if host == nil then
    return parts
  elseif host.problem then
    table.insert(children, kit.note("problem", host.problem, view.width, "error"))
    return parts
  end

  local facts = factsOf(host)
  local taken = style.CONTROL.sm + style.SPACE.sm + kit.factsHeight(#facts) + view.between

  if #facts == 0 then
    table.insert(children, label.quiet(noctalia.tr("host.waiting"), { key = "waiting" }))
    return parts
  end

  table.insert(children, kit.facts("facts", view.width, NAME, facts))
  local asked, height = servers(view, host)
  table.move(asked, 1, #asked, #children + 1, children)
  table.insert(parts, path(view, host, view.height - taken - height - style.CONTROL.sm) :: any)

  return parts
end

return table.freeze(M)
