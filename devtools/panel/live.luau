--!strict
-- The page of a talk with a server, over WebSocket or as server-sent events: the messages as they come, the one that is
-- open, and what to send.

local files = require("../lib/files.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local live = require("../lib/live.luau")
local picks = require("./picks.luau")
local requests = require("../lib/requests.luau")
local storage = require("../shared/storage.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local WIRES: { views.Wire } = { "http", "socket", "events" }
local ROW, PADDING, RADIUS, DOT, GLYPH = 26, 6, 6, 8, 14
local TIME, SIZE, KIND = 92, 66, 90
local FILTER, PAST = 150, 118
local EDITOR, HEADERS = 64, 96
local OPEN = 0.45 -- of the list, for the message that is open
local PAST_LETTERS = 40
local CHOSEN = "primary/0.14"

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

-- HTTP, WebSocket or SSE, for the top of the page.
function M.wires(view: views.View): UiNode
  local children: { UiNode } = {}

  for i, wire in WIRES do
    children[i] = kit.choice(wire, noctalia.tr(`live.wire.{wire}`), view.state.wire == wire, function()
      view.update(function(state)
        state.wire, state.note, state.message = wire, nil, nil
      end)
    end)
  end

  return ui.row({ key = "wires", align = "center" }, children)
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
    M.wires(view),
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
      glyph = if isOff then "plug-connected" else "plug-connected-x",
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

local function options(view: views.View): UiNode
  local state = view.state
  local draft = draftOf(state)

  local children: { UiNode } = { picks.session(view, draft) }
  table.insert(children, picks.proxy(view, draft) :: any)
  table.insert(
    children,
    ui.button({
      key = "headers",
      text = noctalia.tr("live.headers", { count = #requests.headers(draft.headers) }),
      variant = "outline",
      selected = state.hasHeaders,
      controlSize = "sm",
      fontSize = style.TYPE.dense,
      onClick = function()
        view.update(function()
          state.hasHeaders = not state.hasHeaders
          keep(state)
        end)
      end,
    })
  )
  table.insert(children, kit.space())
  table.insert(
    children,
    label.quiet(state.note or "", { key = "note", color = "secondary", maxWidth = view.width * 0.4 })
  )

  return kit.row("options", children)
end

local function status(own: live.State): (string, string)
  if own.problem then
    return own.problem, "error"
  elseif own.state == "open" then
    return noctalia.tr("live.state.open"), style.ON
  elseif own.state == "connecting" then
    return noctalia.tr("live.state.connecting"), "secondary"
  elseif own.closed then
    return noctalia.tr("live.state.closed", { reason = own.closed }), "on_surface_variant"
  end

  return noctalia.tr("live.state.off"), "on_surface_variant"
end

local function heading(view: views.View, own: live.State, width: number): UiNode
  local state = view.state
  local words, color = status(own)
  local counts = noctalia.tr(
    if own.kind == "events" then "live.heard" else "live.counts",
    { received = own.received, sent = own.sent }
  )

  return kit.row("heading", {
    ui.box({ key = "dot", width = DOT, height = DOT, radius = style.round(DOT), fill = color }),
    label.value(words, { key = "state", fontWeight = "semibold", maxWidth = width * 0.4 }),
    label.quiet(counts, { key = "counts", maxWidth = width * 0.25, visible = own.received + own.sent > 0 }),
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
    ui.button({
      key = if state.isPaused then "go" else "pause",
      glyph = if state.isPaused then "player-play" else "player-pause",
      variant = "outline",
      selected = state.isPaused,
      controlSize = "sm",
      tooltip = noctalia.tr(if state.isPaused then "live.go" else "live.pause"),
      onClick = function()
        view.update(function()
          state.isPaused = not state.isPaused
        end)
      end,
    }),
    kit.button({
      key = "clear",
      glyph = "eraser",
      tooltip = noctalia.tr("live.clear"),
      onClick = function()
        view.update(function()
          state.message = nil
        end)
        view.send("hush")
      end,
    }),
  })
end

local function clockOf(t: number): string
  return string.format("%s.%03d", noctalia.formatTime("%H:%M:%S", t // 1000), t % 1000)
end

local function row(view: views.View, entry: live.Entry, hasKinds: boolean, width: number): UiNode
  local state = view.state
  local isChosen = state.message ~= nil and state.message.number == entry.number
  local time, size = style.text(TIME), style.text(SIZE)
  local kind = if hasKinds then style.text(KIND) else 0
  local gaps = (if hasKinds then 4 else 3) * style.GAP.icon
  local children = {
    ui.glyph({
      key = "way",
      name = if entry.isSent then "arrow-up" else "arrow-down",
      size = GLYPH,
      color = if entry.isSent then "primary" else style.ON,
    }),
    label.cell(time, "start", label.quiet(clockOf(entry.t), { fontFamily = style.FONT, fontSize = style.TYPE.mini })),
  }

  if hasKinds then
    table.insert(children, label.cell(kind, "start", label.quiet(entry.kind, { color = "secondary" })))
  end

  table.insert(
    children,
    label.cell(
      width - 2 * PADDING - GLYPH - time - kind - size - gaps,
      "start",
      label.value(entry.text, { fontFamily = style.FONT, fontSize = style.TYPE.dense })
    )
  )
  table.insert(children, label.cell(size, "end", label.quiet(text.size(entry.size))))

  return lit.on(
    `entry:{entry.number}`,
    ui.row({
      key = `entry{entry.number}`,
      height = style.text(ROW),
      paddingH = PADDING,
      gap = style.GAP.icon,
      radius = style.softened(RADIUS),
      fill = if isChosen then CHOSEN else nil,
      align = "center",
      onClick = function()
        view.update(function()
          state.message = if isChosen
            then nil
            else { number = entry.number, text = "", lines = {}, isCut = false, isRead = false }
        end)

        if not isChosen then
          view.send("message", tostring(entry.number))
        end
      end,
    }, children)
  )
end

-- The whole of the message that is open, with JSON on lines of its own.
local function opened(message: views.LiveMessage, width: number, height: number): UiNode
  return ui.column({ key = "opened", width = width, gap = style.GAP.icon, align = "stretch" }, {
    kit.row("actions", {
      label.quiet(if message.isCut then noctalia.tr("live.cut") else "", { key = "cut", maxWidth = width * 0.7 }),
      kit.space(),
      kit.button({
        key = "copy",
        glyph = "copy",
        text = noctalia.tr("live.copy"),
        onClick = function()
          noctalia.copyToClipboard(message.text, "text/plain")
        end,
      }),
    }),
    kit.code(`message{message.number}`, message.lines, width, height - style.CONTROL.sm - style.GAP.icon),
  })
end

local function messages(view: views.View, own: live.State, height: number): UiNode
  local state = view.state
  local width = style.inside(view.width)
  local inner = kit.scrolled(width)
  local rows: { UiNode } = {}
  local hasKinds = own.kind == "events"

  for _, entry in if own.t > 0 then state.entries else {} do
    if live.isIn(entry, state.entryFilter) then
      table.insert(rows, row(view, entry, hasKinds, inner))
    end
  end

  local room = height - 2 * style.GAP.card - style.CONTROL.sm - style.GAP.icon
  local below = if state.message then room * OPEN // 1 else 0
  local above = if state.message then room - below - style.GAP.icon else room
  local children = { heading(view, own, width) }

  if #rows == 0 then
    table.insert(
      children,
      kit.empty(
        "messages",
        noctalia.tr(if own.state == "open" then "live.quiet" else "live.empty"),
        noctalia.tr(`live.empty_detail.{own.kind}`),
        width,
        room
      )
    )
  else
    local list = kit.scroll("rows", width, above, 0, rows)
    local scroll = (list.children :: { UiNode })[1]
    scroll.props.stickToBottom = true
    list.props.translateY = 0
    list.props.height = above
    table.insert(children, list)
  end

  if state.message then
    table.insert(children, opened(state.message, width, below))
  end

  local node = style.card("messages", children, style.GAP.icon)
  node.props.width, node.props.height = view.width, height

  return node
end

local function sending(view: views.View, own: live.State): UiNode
  local state = view.state
  local draft = state.live
  local width = style.inside(view.width)
  local height = math.max(style.text(EDITOR), 2 * style.CONTROL.sm + style.GAP.icon)
  local names = { noctalia.tr("live.past") }

  for i, message in draft.past do
    names[i + 1] = if #message > PAST_LETTERS then `{live.head(message, PAST_LETTERS)}…` else message
  end

  local node = style.card("sending", {
    ui.row({ key = "row", gap = style.GAP.block, align = "end" }, {
      kit.editor(
        `message{state.liveRevision}`,
        draft.message,
        noctalia.tr("live.message_example"),
        width - style.text(PAST) - style.GAP.block,
        height,
        function(typed)
          draft.message = typed
        end
      ),
      ui.column({ key = "actions", width = style.text(PAST), gap = style.GAP.icon, align = "stretch" }, {
        ui.select({
          key = `past{state.liveRevision}`,
          options = names,
          selectedIndex = 0,
          controlSize = "sm",
          enabled = #draft.past > 0,
          onChange = function(index)
            local message = draft.past[tonumber(index) or 0]

            if message then
              view.update(function()
                draft.message = message
                state.liveRevision += 1
              end)
            end
          end,
        }),
        kit.button({
          key = "send",
          glyph = "send",
          text = noctalia.tr("live.send"),
          variant = "primary",
          isEnabled = own.state == "open",
          onClick = function()
            view.update(function()
              send(view)
            end)
          end,
        }),
      }),
    }),
  })
  node.props.width, node.props.height = view.width, height + 2 * style.GAP.card

  return node
end

function M.draw(view: views.View): UiNode
  local state = view.state
  local own = current(view)
  local draft = draftOf(state)
  local children = { top(view, own), options(view) }
  local rest = view.height - 2 * (style.CONTROL.sm + style.GAP.block)

  if state.hasHeaders then
    local height = style.text(HEADERS)
    rest -= height + style.GAP.block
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

  if state.wire == "socket" then
    local below = sending(view, own)
    rest -= (below.props.height :: number) + style.GAP.block
    table.insert(children, messages(view, own, rest))
    table.insert(children, below)
  else
    table.insert(children, messages(view, own, rest))
  end

  return ui.column({ key = "live", width = view.width, gap = style.GAP.block, align = "stretch" }, children)
end

-- Before the panel closes.
function M.leave(state: views.State)
  keep(state)
end

return table.freeze(M)
