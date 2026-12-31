--!strict
-- The captured request that was clicked: what was asked, what came back, and what to do with it.

local comparison = require("../lib/comparison.luau")
local flows = require("../lib/flows.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local pretty = require("../lib/pretty.luau")
local requests = require("../lib/requests.luau")
local snippets = require("../lib/snippets.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

-- What can be done with a captured request, beyond looking at it.
export type Actions = {
  open: (detail: views.Detail, target: string?) -> (), -- in the HTTP client
  trim: (detail: views.Detail) -> (), -- there too: finds what it needs
  compare: (number: string) -> (),
  rule: (detail: views.Detail) -> (),
  chrome: string?, -- the target that looks like the newest Chrome
}

local NARROW = 500
local METHOD = 60
local TOOLS = 300 -- what the buttons of the title take
local CHOICES = 200 -- what the two buttons of the foot take

local M = {}

local function headersOf(value: any): { views.Header }
  local list: { views.Header } = {}

  for _, header in if type(value) == "table" then value :: { any } else {} do
    if type(header) == "table" then
      table.insert(list, { tostring(header[1]), tostring(header[2]) })
    end
  end

  return list
end

function M.headerLines(headers: { views.Header }): { pretty.Line }
  local lines: { pretty.Line } = {}

  for i, header in headers do
    lines[i] = { indent = 0, name = header[1], text = header[2], kind = "text" }
  end

  return lines
end

local function message(value: any): views.Message
  local headers = headersOf(value.headers)
  local body: any = if type(value.body) == "table" then value.body else {}
  local lines, isCut = pretty.lines(tostring(body.text or ""))
  local note = nil

  if body.missing then
    note = noctalia.tr(`detail.{body.missing}`, { size = text.size(tonumber(body.size)) })
  elseif isCut or body.isCut then
    note = noctalia.tr("detail.cut")
  end

  return { headers = headers, headerLines = M.headerLines(headers), lines = lines, note = note }
end

local function facts(value: any): string
  local parts: { string } = {}
  local timings: any = if type(value.timings) == "table" then value.timings else {}

  if type(value.response) == "table" then
    table.insert(parts, tostring(value.response.version))
  end

  if type(value.tls) == "table" and value.tls.version then
    table.insert(parts, tostring(value.tls.version))
  end

  if type(value.rules) == "table" and #value.rules > 0 then
    table.insert(parts, noctalia.tr("detail.ruled"))
  end

  for _, phase in { "connect", "tls", "wait", "receive" } do
    if tonumber(timings[phase]) then
      table.insert(parts, `{noctalia.tr(`phases.{phase}`)} {text.duration(timings[phase])}`)
    end
  end

  return if value.problem then tostring(value.problem) else table.concat(parts, " · ")
end

local function sideOf(value: any, headers: { views.Header }): comparison.Side
  local answer: any = if type(value.response) == "table" then value.response else {}
  local body: any = if type(answer.body) == "table" then answer.body else {}

  return {
    url = tostring(value.request.url),
    status = tonumber(answer.status),
    version = tostring(value.request.version),
    ja4 = if value.ja4 then tostring(value.ja4) else nil,
    headers = headers,
    size = tonumber(body.size) or 0,
  }
end

-- What the addon wrote about one request, ready to draw. nil when the file is of something else.
function M.read(value: any): views.Detail?
  if type(value) ~= "table" or type(value.request) ~= "table" then
    return nil
  end

  local request: any = value.request
  local response: any = if type(value.response) == "table" then value.response else nil
  local asked = message(request)

  return {
    number = tostring(value.number),
    method = tostring(request.method),
    url = tostring(request.url),
    body = if type(request.body) == "table" then tostring(request.body.text or "") else "",
    request = asked,
    response = if response then message(response) else nil,
    answered = if response and type(response.body) == "table" then tostring(response.body.text or "") else "",
    facts = facts(value),
    side = sideOf(value, asked.headers),
  }
end

-- As a request of the HTTP client. What it works out by itself would be wrong for another body.
function M.request(detail: views.Detail): requests.Request
  local request = requests.new()
  local lines: { string } = {}

  for _, header in detail.request.headers do
    local name = string.lower(header[1])

    if name ~= "content-length" and name ~= "host" and name ~= "connection" and string.sub(name, 1, 1) ~= ":" then
      table.insert(lines, `{header[1]}: {header[2]}`)
    end
  end

  request.method, request.url = detail.method, detail.url
  request.headers, request.body = table.concat(lines, "\n"), detail.body

  return request
end

local function copyButtons(view: views.View, detail: views.Detail): { UiNode }
  local children: { UiNode } = {}

  local function add(key: string, content: () -> string)
    table.insert(
      children,
      kit.button({
        key = key,
        text = noctalia.tr(`copy.{key}`),
        onClick = function()
          noctalia.copyToClipboard(content(), "text/plain")
          view.update(function(state)
            state.isCopying = false
          end)
        end,
      })
    )
  end

  for _, language in snippets.LANGUAGES do
    add(language, function()
      return snippets.of(language, M.request(detail))
    end)
  end

  add("answer", function()
    return detail.answered
  end)
  table.insert(
    children,
    kit.button({
      key = "cancel",
      glyph = "x",
      variant = "ghost",
      tooltip = noctalia.tr("cancel"),
      onClick = function()
        view.update(function(state)
          state.isCopying = false
        end)
      end,
    })
  )

  return children
end

-- What finds and compares offer for a request, before `others`.
function M.tools(detail: views.Detail?, actions: Actions, isEnabled: boolean, others: { UiNode }?): { UiNode }
  local isShort = style.isTextLarge()
  local chrome = actions.chrome

  local function tool(key: string, glyph: string, hasText: boolean, canRun: boolean, run: (views.Detail) -> ()): UiNode
    local words = noctalia.tr(`detail.{key}`)

    return kit.button({
      key = key,
      glyph = glyph,
      text = if hasText then words else nil,
      tooltip = if hasText then noctalia.tr(`detail.{key}_detail`) else words,
      isEnabled = isEnabled and canRun,
      onClick = function()
        if detail then
          run(detail)
        end
      end,
    })
  end

  local children = {
    tool("open", "send", not isShort, true, function(own)
      actions.open(own)
    end),
    tool("trim", "filter", not isShort, detail ~= nil and requests.isSafe(M.request(detail)), actions.trim),
    tool("chrome", "fingerprint", false, chrome ~= nil, function(own)
      actions.open(own, chrome)
    end),
  }

  return if others then table.move(others, 1, #others, #children + 1, children) else children
end

local function buttons(view: views.View, detail: views.Detail, actions: Actions?, isNarrow: boolean): { UiNode }
  if view.state.isCopying then
    return copyButtons(view, detail)
  end

  local children: { UiNode } = {}

  if actions then
    children = {
      kit.button({
        key = "rule",
        glyph = "adjustments-plus",
        tooltip = noctalia.tr("detail.rule"),
        onClick = function()
          actions.rule(detail)
        end,
      }),
      kit.button({
        key = "compare",
        glyph = "git-compare",
        tooltip = noctalia.tr("detail.compare"),
        onClick = function()
          actions.compare(detail.number)
        end,
      }),
      kit.button({
        key = "repeat",
        glyph = "send",
        text = noctalia.tr("detail.repeat"),
        onClick = function()
          actions.open(detail)
        end,
      }),
    }
  end

  table.insert(
    children,
    kit.button({
      key = "copy",
      glyph = "copy",
      text = if isNarrow then nil else noctalia.tr("detail.copy"),
      tooltip = if isNarrow then noctalia.tr("detail.copy") else nil,
      onClick = function()
        view.update(function(state)
          state.isCopying = true
        end)
      end,
    })
  )

  return children
end

local function part(view: views.View, name: "body" | "headers"): UiNode
  return kit.choice(name, noctalia.tr(`detail.{name}`), view.state.part == name, function()
    view.update(function(state)
      state.part = name
    end)
  end)
end

local function statusOf(view: views.View, number: string): (string, string)
  for _, flow in view.flows do
    if flow.number == number then
      return tostring(flow.status or "–"), style.statusColor(flow.status, flows.hasFailed(flow))
    end
  end

  return "", "on_surface_variant"
end

local function requestLines(detail: views.Detail): { pretty.Line }
  if #detail.request.lines == 0 then
    return detail.request.headerLines
  end

  local lines = table.clone(detail.request.headerLines)
  table.insert(lines, { indent = 0, text = "", kind = "text" :: pretty.Kind })

  return table.move(detail.request.lines, 1, #detail.request.lines, #lines + 1, lines)
end

local function nothing(reason: "none" | "gone", width: number, height: number): UiNode
  return ui.column({ key = "none", width = width, height = height, align = "center", justify = "center" }, {
    label.quiet(noctalia.tr(`detail.{reason}`), { key = "words", maxWidth = width }),
  })
end

local function drawn(view: views.View, detail: views.Detail, width: number, height: number, actions: Actions?): UiNode
  local isNarrow = width < NARROW
  local status, color = statusOf(view, detail.number)
  local tools = buttons(view, detail, actions, isNarrow)
  local taken = if view.state.isCopying then width * 0.55 elseif isNarrow then 80 else TOOLS
  local answer = detail.response
  local lines = if answer == nil then {} elseif view.state.part == "headers" then answer.headerLines else answer.lines
  local note = if answer then answer.note else nil
  local top, foot = style.CONTROL.sm, style.CONTROL.sm
  local room = height - top - foot - 2 * style.GAP.icon
  local side = if isNarrow then 0 else (width - style.GAP.block) * 0.42

  local panes: { UiNode } = {}

  if not isNarrow then
    panes[1] = kit.code(`request{detail.number}`, requestLines(detail), side, room)
  end

  local rest = if isNarrow then width else width - side - style.GAP.block
  table.insert(panes, kit.code(`answer{detail.number}{view.state.part}`, lines, rest, room))

  return ui.column({ key = "detail", width = width, height = height, gap = style.GAP.icon, align = "stretch" }, {
    ui.row({ key = "title", height = top, gap = style.GAP.icon, align = "center" }, {
      label.value(detail.method, { key = "method", fontFamily = style.FONT, fontWeight = "semibold" }),
      label.value(status, { key = "status", fontFamily = style.FONT, fontWeight = "semibold", color = color }),
      label.value(detail.url, {
        key = "url",
        fontFamily = style.FONT,
        fontSize = style.TYPE.dense,
        maxWidth = math.max(METHOD, width - 2 * METHOD - taken),
      }),
      kit.space(),
      table.unpack(tools),
    }),
    ui.row({ key = "panes", gap = style.GAP.block, align = "start" }, panes),
    ui.row({ key = "foot", height = foot, gap = style.GAP.icon, align = "center" }, {
      label.quiet(note or detail.facts, {
        key = "facts",
        color = if answer then nil else "error",
        maxWidth = width - CHOICES,
      }),
      kit.space(),
      part(view, "body"),
      part(view, "headers"),
    }),
  })
end

function M.draw(view: views.View, width: number, height: number, actions: Actions?): UiNode
  local detail = view.state.detail

  -- What was asked for is with mitmproxy, and goes with it.
  if view.session.capture.state == "off" and (detail and detail.number) ~= view.state.number then
    return nothing("gone", width, height)
  elseif detail == nil then
    return nothing("none", width, height)
  end

  return drawn(view, detail, width, height, actions)
end

return table.freeze(M)
