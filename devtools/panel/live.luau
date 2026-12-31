--!strict
-- The page of a talk with a server, over WebSocket or as server-sent events: the messages as they come, the one that is
-- open, and what to send.

local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local live = require("../lib/live.luau")
local picker = require("./picker.luau")
local picks = require("./picks.luau")
local requests = require("../lib/requests.luau")
local rows = require("../ui/rows.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local WIRES: { views.Wire } = { "http", "socket", "events" }
local GLYPH, TIME, SIZE, KIND = 14, 92, 60, 84
local FILTER = 150
local EDITOR, HEADERS = 64, 96
local OPEN = 0.55 -- of the list, for the message that is open
local PAST_LETTERS = 80

local M = {}

function M.load(state: views.State)
  state.live = live.draft(storage.read(files.LIVE))
end

local function keep(state: views.State)
  storage.write(files.LIVE, state.live)
end

local function draftOf(state: views.State): requests.Request
  return if state.wire == "events" then state.live.events else state.live.socket
end

-- With the variables of the HTTP client.
local function connect(view: views.View)
  local state = view.state
  local filled, missing = requests.filled(draftOf(state), requests.variables(state.book))
  keep(state)

  if filled.url == "" then
    return
  elseif #missing > 0 then
    view.update(function()
      state.note = noctalia.tr("client.missing", { names = table.concat(missing, ", ") })
    end)
    return
  end

  state.note, state.entries, state.message, state.isPaused = nil, {}, nil, false
  storage.write(files.TALKING, { kind = state.wire, request = filled })
  view.send("talk")
end

local function send(view: views.View)
  local draft = view.state.live

  if draft.message == "" then
    return
  end

  live.remember(draft, draft.message)
  keep(view.state)
  storage.write(files.SAYING_NOW, { text = draft.message })
  view.send("say")
end

-- HTTP, WebSocket or SSE, for the top of the window.
function M.wires(view: views.View): UiNode
  local names: { kit.View } = {}

  for i, wire in WIRES do
    names[i] = { id = wire, words = noctalia.tr(`live.wire.{wire}`) }
  end

  return kit.views("wires", names, view.state.wire, function(id)
    view.update(function(state)
      state.wire, state.note, state.message, state.choosing = id :: views.Wire, nil, nil, nil
    end)
  end)
end

-- What the service has of this kind. The talk of the other kind goes on, and shows there.
local function current(view: views.View): live.State
  local own = view.session.live

  return if own and own.kind == view.state.wire then own else live.new(view.state.wire :: live.Kind)
end

local function top(view: views.View, own: live.State): UiNode
  local draft = draftOf(view.state)
  local isOff = own.state == "off"

  return kit.row("top", {
    ui.input({
      key = `address{view.state.wire}`,
      value = draft.url,
      placeholder = noctalia.tr(`live.address.{view.state.wire}`),
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        draft.url = typed
      end,
      onSubmit = function(typed)
        draft.url = typed
        connect(view)
      end,
    }),
    kit.button({
      key = if isOff then "connect" else "leave",
      text = noctalia.tr(if isOff then "live.connect" else "live.leave"),
      variant = if isOff then "primary" else "outline",
      onClick = function()
        if isOff then
          connect(view)
        else
          view.send("hang")
        end
      end,
    }),
  })
end

local function options(view: views.View): (UiNode, UiNode?, number)
  local state = view.state
  local draft = draftOf(state)
  local children, choices, height = picks.draw(view, draft, view.width / 2, false)
  local count = #requests.headers(draft.headers)
  local words = noctalia.tr("live.headers")

  table.insert(
    children,
    kit.button({
      key = "headers",
      text = if count > 0 then `{words} {count}` else words,
      variant = if state.hasHeaders then "outline" else "ghost",
      onClick = function()
        view.update(function()
          state.hasHeaders = not state.hasHeaders
          keep(state)
        end)
      end,
    })
  )

  return kit.row("options", children), choices, height
end

local function status(view: views.View, own: live.State): (string, string?)
  if view.state.note then
    return view.state.note, "error"
  elseif own.problem then
    return own.problem, "error"
  elseif own.state == "off" then
    return if own.closed
      then noctalia.tr("live.state.closed", { reason = own.closed })
      else noctalia.tr("live.state.off"),
      "on_surface_variant"
  end

  return noctalia.tr(`live.state.{own.state}`), nil
end

local function heading(view: views.View, own: live.State): UiNode
  local state = view.state
  local words, color = status(view, own)
  local counts = noctalia.tr(
    if own.kind == "events" then "live.heard" else "live.counts",
    { received = own.received, sent = own.sent }
  )

  return kit.row("heading", {
    label.value(words, { key = "state", color = color, maxWidth = view.width * 0.4 }),
    label.quiet(counts, { key = "counts", maxWidth = view.width * 0.25, visible = own.received + own.sent > 0 }),
    kit.space(),
    ui.input({
      key = "filter",
      width = FILTER,
      value = state.entryFilter,
      placeholder = noctalia.tr("live.filter"),
      controlSize = "sm",
      onChange = function(typed)
        view.update(function()
          state.entryFilter = typed
        end)
      end,
    }),
    kit.toggle(
      if state.isPaused then "go" else "pause",
      if state.isPaused then "player-play" else "player-pause",
      noctalia.tr(if state.isPaused then "live.go" else "live.pause"),
      state.isPaused,
      function()
        view.update(function()
          state.isPaused = not state.isPaused
        end)
      end
    ),
    kit.icon("clear", "eraser", noctalia.tr("live.clear"), function()
      view.update(function()
        state.message = nil
      end)
      view.send("hush")
    end),
  })
end

local function clockOf(t: number): string
  return string.format("%s.%03d", noctalia.formatTime("%H:%M:%S", t // 1000), t % 1000)
end

local function item(view: views.View, entry: live.Entry, hasKinds: boolean): rows.Item
  local state = view.state
  local isChosen = state.message ~= nil and state.message.number == entry.number
  local time, size, kind = style.text(TIME), style.text(SIZE), if hasKinds then style.text(KIND) else 0
  local gaps = (if hasKinds then 4 else 3) * style.SPACE.sm
  local width = view.width - tokens.SCROLL_GUTTER - GLYPH - time - size - kind - gaps
  local children = {
    ui.glyph({
      key = "way",
      name = if entry.isSent then "arrow-up" else "arrow-down",
      size = GLYPH,
      color = "on_surface_variant",
    }),
    label.cell(time, "start", label.quiet(clockOf(entry.t), { fontFamily = style.FONT, fontSize = style.TYPE.mini })),
    label.cell(width, "start", label.value(entry.text, { fontFamily = style.FONT, fontSize = style.TYPE.dense })),
    label.cell(size, "end", label.quiet(text.size(entry.size))),
  }

  if hasKinds then
    table.insert(children, 3, label.cell(kind, "start", label.quiet(entry.kind)))
  end

  return rows.item(`entry{entry.number}`, rows.lines(1), children, isChosen, function()
    view.update(function()
      state.message = if isChosen
        then nil
        else { number = entry.number, text = "", lines = {}, isCut = false, isRead = false }
    end)

    if not isChosen then
      view.send("message", tostring(entry.number))
    end
  end)
end

-- The whole of the message that is open, with JSON on lines of its own.
local function opened(message: views.LiveMessage, width: number, height: number): UiNode
  return ui.column({ key = "opened", width = width, gap = style.GAP.icon, align = "stretch" }, {
    kit.row("actions", {
      label.quiet(if message.isCut then noctalia.tr("live.cut") else "", { key = "cut", maxWidth = width * 0.7 }),
      kit.space(),
      kit.button({
        key = "copy",
        text = noctalia.tr("live.copy"),
        onClick = function()
          noctalia.copyToClipboard(message.text, "text/plain")
        end,
      }),
    }),
    kit.code(`message{message.number}`, message.lines, width, height - style.CONTROL.sm - style.GAP.icon),
  })
end

local function messages(view: views.View, own: live.State, height: number): views.Part
  local state, width = view.state, view.width
  local items: { rows.Item } = {}

  for _, entry in if own.t > 0 then state.entries else {} do
    if live.isIn(entry, state.entryFilter) then
      table.insert(items, item(view, entry, own.kind == "events"))
    end
  end

  local room = height - style.CONTROL.sm - style.GAP.icon
  local below = if state.message then room * OPEN // 1 else 0
  local children = { heading(view, own) }

  if #items > 0 then
    table.insert(children, rows.list("rows", width, room - below, items, true))
  end

  if state.message then
    table.insert(children, kit.space())
    table.insert(children, opened(state.message, width, below - 2 * style.GAP.icon))
  end

  return { key = "messages", children = { ui.column({ key = "all", height = height, gap = style.GAP.icon }, children) } }
end

local function pastOf(view: views.View, width: number): picker.Pick
  local state = view.state
  local draft = state.live
  local names, ids = { noctalia.tr("live.past") }, { "" }

  for i, message in draft.past do
    names[i + 1] = if #message > PAST_LETTERS then `{live.head(message, PAST_LETTERS)}…` else message
    ids[i + 1] = tostring(i)
  end

  return {
    key = "past",
    width = width,
    names = names,
    ids = ids,
    chosen = "",
    onPick = function(id)
      local message = draft.past[tonumber(id) or 0]

      if message then
        view.update(function()
          draft.message = message
          state.liveRevision += 1
        end)
      end
    end,
  }
end

local function sending(view: views.View, own: live.State): (views.Part, number)
  local state, width = view.state, view.width
  local draft = state.live
  local height = style.text(EDITOR)
  local children: { UiNode } = {}
  local taken = height + style.CONTROL.sm + style.GAP.icon

  if state.choosing == "past" then
    local pick = pastOf(view, width)
    table.insert(children, picker.choices(view, pick) :: any)
    taken += picker.height(pick) + 2 * style.SPACE.xs + style.GAP.icon
  end

  table.insert(
    children,
    kit.editor(
      `message{state.liveRevision}`,
      draft.message,
      noctalia.tr("live.message_example"),
      width,
      height,
      function(typed)
        draft.message = typed
      end
    )
  )

  local actions = {
    kit.space(),
    kit.button({
      key = "send",
      text = noctalia.tr("live.send"),
      variant = "primary",
      isEnabled = own.state == "open",
      onClick = function()
        view.update(function()
          send(view)
        end)
      end,
    }),
  }

  if #draft.past > 0 then
    table.insert(actions, 1, picker.draw(view, pastOf(view, style.text(FILTER))))
  end

  table.insert(children, kit.row("actions", actions))

  return { key = "sending", children = children, gap = style.GAP.icon }, taken
end

function M.draw(view: views.View): { views.Part }
  local state = view.state
  local own, draft = current(view), draftOf(state)
  local line, choices, open = options(view)
  local children = { top(view, own), line }
  local rest = view.height - 2 * style.CONTROL.sm - style.SPACE.sm - view.between

  if choices then
    table.insert(children, choices)
    rest -= open + style.SPACE.sm
  end

  if state.hasHeaders then
    local height = style.text(HEADERS)
    rest -= height + style.SPACE.sm
    table.insert(
      children,
      kit.editor(
        `headers{state.wire}`,
        draft.headers,
        noctalia.tr("live.headers_example"),
        view.width,
        height,
        function(typed)
          draft.headers = typed
        end
      )
    )
  end

  local parts: { views.Part } = { { key = "address", children = children, gap = style.SPACE.sm } }

  if state.wire == "socket" then
    local below, taken = sending(view, own)
    table.insert(parts, messages(view, own, rest - taken - view.between))
    table.insert(parts, below)
  else
    table.insert(parts, messages(view, own, rest))
  end

  return parts
end

-- Before the window closes.
function M.leave(state: views.State)
  keep(state)
end

return table.freeze(M)
