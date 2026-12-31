--!strict
-- What came back to the HTTP client, how long each part of it took, and the headers and the body that are sent.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local needs = require("../lib/needs.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local TABS: { views.Tab } = { "answer", "received", "headers", "body" }
local PHASES = { "dns", "tcp", "tls", "wait", "receive" }
local COLORS: { [string]: string } = {
  dns = "secondary",
  tcp = "tertiary",
  tls = "error",
  wait = "primary",
  receive = "on_surface_variant",
}
local BAR, DOT, LEAST = 6, 6, 2
local LINE = 20

local M = {}

local function phases(own: sessions.Phases, width: number): { UiNode }
  local total = 0
  local parts: { UiNode }, names: { UiNode } = {}, {}
  local gaps = (#PHASES - 1) * style.GAP.mark

  for _, name in PHASES do
    total += (own :: any)[name]
  end

  for i, name in PHASES do
    local time = (own :: any)[name]
    parts[i] = ui.box({
      key = name,
      width = math.max(LEAST, (width - gaps - #PHASES * LEAST) * time / math.max(1, total)),
      height = BAR,
      radius = style.round(BAR),
      fill = COLORS[name],
    })
    names[i] = kit.row(name, {
      ui.box({ key = "dot", width = DOT, height = DOT, radius = style.round(DOT), fill = COLORS[name] }),
      label.quiet(noctalia.tr(`phases.{name}`), { key = "name", fontSize = style.TYPE.mini }),
      label.value(text.duration(time), { key = "time", fontSize = style.TYPE.mini }),
    })
  end

  return {
    ui.row({ key = "bar", gap = style.GAP.mark, align = "center" }, parts),
    ui.row({ key = "names", height = style.text(LINE), justify = "space_between", align = "center" }, names),
  }
end

local function summary(view: views.View, width: number): { UiNode }
  local sending = view.session.sending
  local own = sending.answer

  if sending.problem then
    local words = if sending.problem == "timeout" then noctalia.tr("client.timeout") else sending.problem
    return { label.value(words, { key = "problem", color = "error", maxWidth = width, maxLines = 2 }) }
  elseif sending.state == "sending" then
    return { label.quiet(noctalia.tr("client.sending"), { key = "sending" }) }
  elseif own == nil then
    return {}
  end

  local facts = { text.size(own.size), `HTTP/{own.version}`, own.address }

  if own.redirects > 0 then
    table.insert(facts, noctalia.trp("client.redirects", own.redirects))
  end

  if sending.isPlain then
    table.insert(facts, noctalia.tr("client.plain"))
  end

  local children: { UiNode } = {
    ui.row({ key = "summary", gap = style.GAP.block, align = "center" }, {
      label.value(tostring(own.status), { key = "status", fontWeight = "bold", color = style.statusColor(own.status) }),
      label.value(text.duration(own.total), { key = "total", fontWeight = "semibold" }),
      label.quiet(table.concat(facts, " · "), { key = "facts", maxWidth = width * 0.75 }),
    }),
  }

  return table.move(phases(own.phases, width), 1, 2, 2, children)
end

local function measured(measure: sessions.Measure, width: number): UiNode
  local parts = {
    `p50 {text.duration(measure.p50)}`,
    `p95 {text.duration(measure.p95)}`,
    noctalia.trp("client.failed", measure.failed),
  }

  if measure.limitedAt then
    table.insert(parts, noctalia.tr("client.limited", { position = measure.limitedAt }))
  end

  return ui.row({ key = "measure", gap = style.GAP.block, align = "center" }, {
    label.value(noctalia.tr("client.measured", { times = measure.times, together = measure.together }), {
      key = "times",
      fontWeight = "semibold",
    }),
    label.quiet(table.concat(parts, " · "), { key = "parts", maxWidth = width * 0.7 }),
  })
end

-- What the request can do without, once that was tried for the one in the editor.
local function trimmed(view: views.View, width: number, onDrop: ({ string }) -> ()): UiNode?
  local state, sending = view.state, view.session.sending
  local asked, trim = state.trimmed, sending.trim

  if sending.state == "trimming" then
    return label.quiet(noctalia.tr("client.trimming", { count = sending.tried or 0 }), { key = "trimming" })
  elseif asked == nil or trim == nil or asked.revision ~= state.revision or trim.t < asked.t then
    return nil
  end

  local removed = trim.removed

  if removed == nil then
    return label.quiet(noctalia.tr("client.refused", { count = trim.sent }), { key = "refused", maxWidth = width })
  end

  local needed: { string } = {}

  for _, unit in needs.units(state.book.draft) do
    if not table.find(removed, unit) then
      table.insert(
        needed,
        if unit == "session" then noctalia.tr("client.cookies") else (string.gsub(unit, "^%l+ ", ""))
      )
    end
  end

  local words = if #needed == 0
    then noctalia.tr("client.needs_nothing")
    else noctalia.tr("client.needs", { names = table.concat(needed, ", ") })

  return kit.row("trimmed", {
    label.value(words, { key = "words", fontWeight = "semibold", maxWidth = width * 0.7, maxLines = 2 }),
    kit.space(),
    kit.button({
      key = "drop",
      text = noctalia.trp("client.drop", #removed),
      isEnabled = #removed > 0,
      onClick = function()
        onDrop(removed)
      end,
    }),
  })
end

local function editor(view: views.View, field: "headers" | "body", width: number, height: number): UiNode
  local draft: any = view.state.book.draft
  local example = noctalia.tr(`client.{field}_example`)

  return kit.editor(`{field}{view.state.revision}`, draft[field], example, width, height, function(typed)
    draft[field] = typed
  end)
end

local function content(view: views.View, width: number, height: number): UiNode
  local tab = view.state.tab

  if tab == "headers" or tab == "body" then
    return editor(view, tab, width, height)
  end

  local own = view.session.sending.answer
  local lines = if tab == "answer" then view.state.lines else view.state.received

  if own == nil then
    return kit.empty("send", noctalia.tr("client.nothing"), noctalia.tr("client.nothing_detail"), width, height)
  end

  return kit.code(`{tab}{own.t}`, lines, width, height)
end

function M.draw(view: views.View, width: number, height: number, onDrop: ({ string }) -> ()): UiNode
  local room = style.inside(width)
  local top = summary(view, room)
  local names = if style.isTextLarge() then "client.tab_short" else "client.tab"
  local tabs: { UiNode } = {}

  for i, tab in TABS do
    tabs[i] = kit.choice(tab, noctalia.tr(`{names}.{tab}`), view.state.tab == tab, function()
      view.update(function(state)
        state.tab = tab
      end)
    end)
  end

  local children = table.clone(top)
  local measure = view.session.sending.measure
  local taken = (if #top > 0 then style.text(LINE) else 0)
    + (if #top > 1 then BAR + style.text(LINE) + 2 * style.GAP.icon else 0)

  if measure or view.session.sending.state == "measuring" then
    taken += style.text(LINE) + style.GAP.icon
    table.insert(
      children,
      if measure and view.session.sending.state ~= "measuring"
        then measured(measure, room)
        else label.quiet(noctalia.tr("client.measuring"), { key = "measuring" })
    )
  end

  local trim = trimmed(view, room, onDrop)

  if trim then
    taken += style.CONTROL.sm + style.GAP.icon
    table.insert(children, trim)
  end

  table.insert(children, ui.row({ key = "tabs", align = "center" }, tabs))
  taken += style.CONTROL.sm + 2 * style.GAP.icon + 2 * style.GAP.card
  table.insert(children, content(view, room, math.max(style.CONTROL.lg, height - taken)))

  local card = style.card("answer", children, style.GAP.icon)
  card.props.height = height

  return card
end

return table.freeze(M)
