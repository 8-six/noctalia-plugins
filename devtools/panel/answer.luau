--!strict
-- What came back to the HTTP client, how long each part of it took, and the headers and the body that are sent.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local needs = require("../lib/needs.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local TABS: { views.Tab } = { "answer", "received", "headers", "body" }
local PHASES = { "dns", "tcp", "tls", "wait", "receive" }
local LINE = 20
local FIRST_ERROR = 400

local M = {}

local function phases(own: sessions.Phases): string
  local parts: { string } = {}

  for i, name in PHASES do
    parts[i] = `{noctalia.tr(`phases.{name}`)} {text.duration((own :: any)[name])}`
  end

  return table.concat(parts, ", ")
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

  local facts = { text.duration(own.total), text.size(own.size), `HTTP/{own.version}`, own.address }

  if own.redirects > 0 then
    table.insert(facts, noctalia.trp("client.redirects", own.redirects))
  end

  if sending.isPlain then
    table.insert(facts, noctalia.tr("client.plain"))
  end

  return {
    ui.row({ key = "summary", gap = style.SPACE.sm, align = "center" }, {
      label.value(tostring(own.status), {
        key = "status",
        fontWeight = "semibold",
        color = if own.status >= FIRST_ERROR then "error" else nil,
      }),
      label.quiet(table.concat(facts, ", "), { key = "facts", color = "on_surface", maxWidth = width * 0.9 }),
    }),
    label.quiet(phases(own.phases), { key = "phases", maxWidth = width }),
  }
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
    label.quiet(table.concat(parts, ", "), { key = "parts", maxWidth = width * 0.7 }),
  })
end

-- What the request can do without, once that was tried for the one in the editor.
local function neededWords(draft: requests.Request, removed: { string }): string
  local needed: { string } = {}

  for _, unit in needs.units(draft) do
    if not table.find(removed, unit) then
      table.insert(
        needed,
        if unit == "session" then noctalia.tr("client.cookies") else (string.gsub(unit, "^%l+ ", ""))
      )
    end
  end

  return if #needed == 0
    then noctalia.tr("client.needs_nothing")
    else noctalia.tr("client.needs", { names = table.concat(needed, ", ") })
end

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

  local shown = {
    label.value(
      neededWords(state.book.draft, removed),
      { key = "words", fontWeight = "semibold", maxWidth = width * 0.7, maxLines = 2 }
    ),
    kit.space(),
  }

  if #removed > 0 then
    table.insert(
      shown,
      kit.button({
        key = "drop",
        text = noctalia.trp("client.drop", #removed),
        onClick = function()
          onDrop(removed)
        end,
      })
    )
  end

  return kit.row("trimmed", shown)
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
    return ui.column({ key = "nothing", height = height })
  end

  return kit.code(`{tab}{own.t}`, lines, width, height)
end

-- What the last sending told, over what is chosen of the request and its answer. All of it is `height` high.
function M.draw(view: views.View, width: number, height: number, onDrop: ({ string }) -> ()): UiNode
  local names: { kit.View } = {}

  for i, tab in TABS do
    names[i] = { id = tab, words = noctalia.tr(`client.tab.{tab}`) }
  end

  local children: { UiNode } = {
    kit.views("tabs", names, view.state.tab, function(id)
      view.update(function(state)
        state.tab = id :: views.Tab
      end)
    end),
  }
  local top = summary(view, width)
  local taken = style.CONTROL.sm + #top * (style.text(LINE) + style.GAP.icon)
  table.move(top, 1, #top, 2, children)

  local measure = view.session.sending.measure
  local isMeasuring = view.session.sending.state == "measuring"

  if measure or isMeasuring then
    taken += style.text(LINE) + style.GAP.icon
    table.insert(
      children,
      if measure and not isMeasuring
        then measured(measure, width)
        else label.quiet(noctalia.tr("client.measuring"), { key = "measuring" })
    )
  end

  local trim = trimmed(view, width, onDrop)

  if trim then
    taken += style.CONTROL.sm + style.GAP.icon
    table.insert(children, trim)
  end

  table.insert(children, content(view, width, math.max(style.CONTROL.lg, height - taken - style.GAP.icon)))

  return ui.column({ key = "answer", width = width, gap = style.GAP.icon, align = "stretch" }, children)
end

return table.freeze(M)
