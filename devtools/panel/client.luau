--!strict
-- The page of the HTTP client: the saved requests at the left, the one being edited and its answer at the right.

local answer = require("./answer.luau")
local browsers = require("../lib/browsers.luau")
local collection = require("./collection.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local requests = require("../lib/requests.luau")
local sessions = require("../lib/session.luau")
local snippets = require("../lib/snippets.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

export type Actions = {
  send: (times: number, together: number) -> (),
  trim: () -> (),
  drop: (units: { string }) -> (), -- from the draft
  save: () -> (),
  open: (request: requests.Request) -> (), -- in the editor
  remove: (id: string) -> (),
  importClipboard: () -> (),
  importFile: (path: string) -> (),
  keep: () -> (), -- writes the book down
  filled: () -> requests.Request, -- the draft with its variables
}

local LIST, METHOD, PICK, NARROW_PICK = 190, 108, 150, 118
local TIMES, TOGETHER = { 10, 20, 50, 100 }, { 1, 4, 10 }

local M = {}

local function url(view: views.View, actions: Actions): UiNode
  local draft = view.state.book.draft
  local sending = view.session.sending.state ~= "idle"

  local function send()
    if draft.url == "" then
      return
    elseif requests.isSafe(draft) or draft.method == "POST" or view.state.confirming == "send" then
      actions.send(1, 1)
    else
      view.update(function(state)
        state.confirming = "send"
      end)
    end
  end

  return kit.row("url", {
    ui.row({ key = "method", width = METHOD }, {
      ui.select({
        key = "select",
        options = requests.METHODS :: any,
        selectedIndex = (table.find(requests.METHODS, draft.method) or 1) - 1,
        controlSize = "sm",
        flexGrow = 1,
        onChange = function(index)
          view.update(function()
            draft.method = requests.METHODS[(tonumber(index) or 0) + 1] or "GET"
          end)
        end,
      }),
    }),
    ui.input({
      key = `address{view.state.revision}`,
      value = draft.url,
      placeholder = "https://example.com/{{path}}",
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        draft.url = typed
      end,
      onSubmit = send,
    }),
    if sending
      then kit.button({
        key = "abort",
        glyph = "x",
        text = noctalia.tr("cancel"),
        onClick = function()
          view.send("abort")
        end,
      })
      else kit.button({
        key = "send",
        glyph = "send",
        text = noctalia.tr(if view.state.confirming == "send" then "client.sure" else "client.send"),
        variant = if view.state.confirming == "send" then "destructive" else "primary",
        onClick = send,
      }),
  })
end

local function hasProxies(view: views.View): boolean
  return #view.state.proxies > 0 or view.state.book.draft.proxy ~= ""
end

type Pick = { key: string, names: { string }, ids: { string }, chosen: string, onPick: (string) -> () }

-- A choice of names whose first one stands for none.
local function pick(view: views.View, own: Pick): UiNode
  local key, names, ids, chosen, onPick = own.key, own.names, own.ids, own.chosen, own.onPick

  return ui.row({ key = key, width = if hasProxies(view) then NARROW_PICK else PICK }, {
    ui.select({
      key = "select",
      options = names,
      selectedIndex = (table.find(ids, chosen) or 1) - 1,
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(index)
        onPick(ids[(tonumber(index) or 0) + 1] or "")
      end,
    }),
  })
end

local function target(view: views.View): UiNode
  local draft = view.state.book.draft

  if not sessions.has(view.session, "curl-impersonate") then
    return kit.button({
      key = "target",
      glyph = "download",
      text = noctalia.tr("client.as_browser"),
      tooltip = noctalia.tr("tools.curl-impersonate.without"),
      onClick = function()
        view.openTool("curl-impersonate")
      end,
    })
  end

  local ids, names = { "" }, { noctalia.tr("client.as_curl") }

  for _, name in view.session.targets do
    table.insert(ids, name)
    local browser, version = string.match(name, "^(%l+)(%d+)$")
    table.insert(names, `{string.upper(string.sub(browser or name, 1, 1))}{string.sub(browser or name, 2)} {version}`)
  end

  return pick(view, {
    key = "target",
    names = names,
    ids = ids,
    chosen = draft.target,
    onPick = function(id)
      draft.target = id
    end,
  })
end

local function session(view: views.View): UiNode
  local draft = view.state.book.draft
  local ids, names = { "" }, { noctalia.tr("client.no_session") }

  for _, profile in view.session.profiles do
    table.insert(ids, profile.id)
    table.insert(names, noctalia.tr("client.session", { name = profile.name }))
  end

  return pick(view, {
    key = "session",
    names = names,
    ids = ids,
    chosen = draft.session,
    onPick = function(id)
      draft.session = id
    end,
  })
end

local function proxy(view: views.View): UiNode
  local draft = view.state.book.draft
  local ids, names = { "" }, { noctalia.tr("client.no_proxy") }

  for _, saved in view.state.proxies do
    table.insert(ids, saved.address)
    table.insert(names, saved.name)
  end

  -- One that came with an imported request.
  if not table.find(ids, draft.proxy) then
    table.insert(ids, draft.proxy)
    table.insert(names, browsers.proxyName(draft.proxy))
  end

  return pick(view, {
    key = "proxy",
    names = names,
    ids = ids,
    chosen = draft.proxy,
    onPick = function(address)
      draft.proxy = address
    end,
  })
end

local function toggle(view: views.View, field: "isMeasuring" | "isCopying" | "isNaming"): () -> ()
  return function()
    view.update(function(state: any)
      local isOn = state[field]
      state.isMeasuring, state.isCopying, state.isNaming, state.confirming = false, false, false, nil
      state[field] = not isOn
    end)
  end
end

local function measureRow(view: views.View, actions: Actions): UiNode
  local state = view.state
  local children: { UiNode } = {}

  for _, times in TIMES do
    table.insert(
      children,
      kit.choice(`times{times}`, `{times}×`, state.times == times, function()
        view.update(function()
          state.times = times
        end)
      end)
    )
  end

  table.insert(children, label.quiet(noctalia.tr("client.together"), { key = "together" }))

  for _, together in TOGETHER do
    table.insert(
      children,
      kit.choice(`together{together}`, tostring(together), state.together == together, function()
        view.update(function()
          state.together = together
        end)
      end)
    )
  end

  local isSafe = requests.isSafe(state.book.draft)
  table.insert(children, kit.space())
  table.insert(
    children,
    kit.button({
      key = "measure",
      text = noctalia.tr(if state.confirming == "measure" then "client.sure" else "client.measure"),
      variant = if state.confirming == "measure" then "destructive" else "primary",
      isEnabled = view.session.sending.state == "idle",
      onClick = function()
        if isSafe or state.confirming == "measure" then
          actions.send(state.times, state.together)
        else
          view.update(function()
            state.confirming = "measure"
          end)
        end
      end,
    })
  )

  return kit.row("measuring", children)
end

local function copyRow(view: views.View, actions: Actions): UiNode
  local children: { UiNode } = { label.quiet(noctalia.tr("client.copy_as"), { key = "words" }) }

  for _, language in snippets.LANGUAGES do
    table.insert(
      children,
      kit.button({
        key = language,
        text = noctalia.tr(`copy.{language}`),
        onClick = function()
          noctalia.copyToClipboard(snippets.of(language, actions.filled()), "text/plain")
          view.update(function(state)
            state.isCopying = false
          end)
        end,
      })
    )
  end

  return kit.row("copying", children)
end

local function namingRow(view: views.View, actions: Actions): UiNode
  local draft: any = view.state.book.draft

  local function field(key: "folder" | "name"): UiNode
    return ui.input({
      key = `{key}{view.state.revision}`,
      value = draft[key],
      placeholder = noctalia.tr(`client.{key}`),
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(typed)
        draft[key] = typed
      end,
      onSubmit = function()
        actions.save()
      end,
    })
  end

  return kit.row("naming", {
    field("folder"),
    field("name"),
    kit.button({ key = "save", text = noctalia.tr("client.save"), variant = "primary", onClick = actions.save }),
  })
end

local function options(view: views.View, actions: Actions): UiNode
  local state = view.state

  local function action(key: string, glyph: string, isOn: boolean, onClick: () -> ()): UiNode
    return ui.button({
      key = key,
      glyph = glyph,
      variant = "outline",
      selected = isOn,
      controlSize = "sm",
      tooltip = noctalia.tr(`client.{key}`),
      onClick = onClick,
    })
  end

  return kit.row("options", {
    target(view),
    session(view),
    if hasProxies(view) then proxy(view) else nil :: any,
    kit.space(),
    kit.button({
      key = "trim",
      glyph = "filter",
      tooltip = noctalia.tr("client.trim"),
      isEnabled = requests.isSafe(state.book.draft) and view.session.sending.state == "idle",
      onClick = actions.trim,
    }),
    action("repeat", "repeat", state.isMeasuring, toggle(view, "isMeasuring")),
    action("copy", "copy", state.isCopying, toggle(view, "isCopying")),
    action("save", "device-floppy", state.isNaming, toggle(view, "isNaming")),
  })
end

function M.draw(view: views.View, actions: Actions): UiNode
  local width = view.width - LIST - style.GAP.block
  local children = { url(view, actions), options(view, actions) }
  local state = view.state

  if state.isMeasuring then
    table.insert(children, measureRow(view, actions))
  elseif state.isCopying then
    table.insert(children, copyRow(view, actions))
  elseif state.isNaming then
    table.insert(children, namingRow(view, actions))
  end

  if state.note then
    table.insert(
      children,
      label.quiet(state.note, { key = "note", maxWidth = width, maxLines = 2, color = "secondary" })
    )
  end

  local taken = #children * (style.CONTROL.sm + style.GAP.block)
  table.insert(children, answer.draw(view, width, view.height - taken, actions.drop))

  return ui.row({ key = "client", gap = style.GAP.block, align = "start" }, {
    collection.draw(view, LIST, actions),
    ui.column({ key = "editor", width = width, gap = style.GAP.block, align = "stretch" }, children),
  })
end

return table.freeze(M)
