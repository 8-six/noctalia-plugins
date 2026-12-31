--!strict
-- The captured request that was clicked: what was asked, what came back, and what to do with it.

local comparison = require("../lib/comparison.luau")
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

local BUTTONS = 200 -- what the buttons of the title take
local LEAST = 80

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

  return if value.problem then tostring(value.problem) else table.concat(parts, ", ")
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

  add("address", function()
    return detail.url
  end)
  add("answer", function()
    return detail.answered
  end)

  return children
end

-- What finds and compares offer for a request too. Without a `detail`, they wait for it.
function M.tools(detail: views.Detail?, actions: Actions): { UiNode }
  local chrome = actions.chrome

  local function tool(key: string, canRun: boolean, run: (views.Detail) -> ()): UiNode
    return kit.button({
      key = key,
      text = noctalia.tr(`detail.{key}`),
      tooltip = noctalia.tr(`detail.{key}_detail`),
      isEnabled = detail ~= nil and canRun,
      onClick = function()
        if detail then
          run(detail)
        end
      end,
    })
  end

  return {
    tool("trim", detail ~= nil and requests.isSafe(M.request(detail)), actions.trim),
    tool("chrome", chrome ~= nil, function(own)
      actions.open(own, chrome)
    end),
  }
end

local function moreButtons(detail: views.Detail, actions: Actions): { UiNode }
  local children = {
    kit.button({
      key = "compare",
      text = noctalia.tr("detail.compare"),
      onClick = function()
        actions.compare(detail.number)
      end,
    }),
    kit.button({
      key = "rule",
      text = noctalia.tr("detail.rule"),
      onClick = function()
        actions.rule(detail)
      end,
    }),
  }
  local tools = M.tools(detail, actions)

  return table.move(tools, 1, #tools, #children + 1, children)
end

local function title(view: views.View, detail: views.Detail, actions: Actions): UiNode
  local path = string.match(detail.url, "^%a+://[^/]+(/.*)$") or detail.url

  local function flip(field: "isCopying" | "hasMore"): () -> ()
    return function()
      view.update(function(state: any)
        local isOn = state[field]
        state.isCopying, state.hasMore = false, false
        state[field] = not isOn
      end)
    end
  end

  return kit.row("title", {
    label.value(`{detail.method} {path}`, {
      key = "address",
      fontFamily = style.FONT,
      fontSize = style.TYPE.dense,
      fontWeight = "semibold",
      maxWidth = math.max(LEAST, view.width - style.text(BUTTONS)),
    }),
    kit.space(),
    kit.button({
      key = "repeat",
      text = noctalia.tr("detail.repeat"),
      tooltip = noctalia.tr("detail.repeat_detail"),
      onClick = function()
        actions.open(detail)
      end,
    }),
    kit.button({ key = "copy", text = noctalia.tr("detail.copy"), onClick = flip("isCopying") }),
    kit.toggle("more", "dots", noctalia.tr("detail.more"), view.state.hasMore, flip("hasMore")),
  })
end

local function linesOf(view: views.View, detail: views.Detail): { pretty.Line }
  local answer = detail.response

  if view.state.part == "request" then
    local lines = table.clone(detail.request.headerLines)

    if #detail.request.lines > 0 then
      table.insert(lines, { indent = 0, text = "", kind = "text" :: pretty.Kind })
    end

    return table.move(detail.request.lines, 1, #detail.request.lines, #lines + 1, lines)
  elseif answer == nil then
    return {}
  end

  return if view.state.part == "headers" then answer.headerLines else answer.lines
end

local function parts(view: views.View): UiNode
  local names: { kit.View } = {}

  for i, name in { "answer", "headers", "request" } do
    names[i] = { id = name, words = noctalia.tr(`detail.part.{name}`) }
  end

  return kit.views("parts", names, view.state.part, function(id)
    view.update(function(state: any)
      state.part = id
    end)
  end)
end

-- nil while no request is open.
function M.draw(view: views.View, height: number, actions: Actions): views.Part?
  local detail, state = view.state.detail, view.state

  -- What was asked for is with mitmproxy, and goes with it.
  if view.session.capture.state == "off" and state.number and (detail and detail.number) ~= state.number then
    return { key = "detail", children = { kit.note("gone", noctalia.tr("detail.gone"), view.width) } }
  elseif detail == nil then
    return nil
  end

  local note = if detail.response then detail.response.note else nil
  local children: { UiNode } = { title(view, detail, actions) }
  local taken = 2 * style.CONTROL.sm + style.text(style.TYPE.title) + 3 * style.SPACE.sm

  if state.isCopying or state.hasMore then
    taken += style.CONTROL.sm + style.SPACE.sm
    table.insert(
      children,
      kit.row("under", if state.isCopying then copyButtons(view, detail) else moreButtons(detail, actions))
    )
  end

  table.insert(
    children,
    label.quiet(note or detail.facts, {
      key = "facts",
      color = if detail.response then nil else "error",
      maxWidth = view.width,
    })
  )
  table.insert(children, parts(view))
  table.insert(
    children,
    kit.code(`{detail.number}{state.part}`, linesOf(view, detail), view.width, math.max(LEAST, height - taken))
  )

  return { key = "detail", children = children, gap = style.SPACE.sm }
end

return table.freeze(M)
