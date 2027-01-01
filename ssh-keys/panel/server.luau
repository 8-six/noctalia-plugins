--!strict
-- The page that makes or changes the key of some servers.

local account = require("./account.luau")
local book = require("../lib/book.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local PORT = 92

local M = {}

local function wrong(problem: string?, name: string): string?
  return if problem == name then noctalia.tr(`missing.{name}`) else nil
end

local function where(view: views.View, draft: views.ServerDraft, problem: string?): UiNode
  local one = draft.server

  local function input(name: string, value: string, width: number, onChange: (string) -> ()): UiNode
    return form.field(
      name,
      noctalia.tr(`server.{name}`),
      form.input(`{draft.serial}:{name}`, value, noctalia.tr(`server.{name}_hint`), function(words)
        onChange(words)
        view.handlers.draw()
      end),
      width,
      wrong(problem, name)
    )
  end

  return form.card("where", noctalia.tr("server.title"), nil, nil, {
    input("hosts", draft.hosts, view.inside, function(words)
      draft.hosts = words
    end),
    ui.row({ key = "login", gap = style.GAP.block, align = "start" }, {
      input("user", one.user, view.inside - PORT - style.GAP.block, function(words)
        one.user = words
      end),
      input("port", draft.port, PORT, function(words)
        draft.port = words
      end),
    }),
    input("jump", one.jump, view.inside, function(words)
      one.jump = words
    end),
  })
end

local function key(view: views.View, draft: views.ServerDraft, problem: string?): UiNode
  local one, shown = draft.server, view.state.book
  local names: { string } = {}
  local picked: number? = nil

  for i, each in shown.keys do
    names[i] = text.keyName(shown, each.blob)
    picked = if each.blob == one.key then i else picked
  end

  return form.card("key", noctalia.tr("server.key"), nil, nil, {
    form.field(
      "key",
      noctalia.tr("key.login"),
      form.select(names, picked, noctalia.tr("key.pick"), view.inside, function(index)
        one.key = shown.keys[index].blob
        view.handlers.draw()
      end),
      view.inside,
      wrong(problem, "key")
    ),
    form.switch("forwards", one.forwards, view.inside, function(isOn)
      one.forwards = isOn
      view.handlers.draw()
    end),
  })
end

local function problemOf(draft: views.ServerDraft): string?
  draft.server.hosts = book.hosts(draft.hosts) or {}

  return book.serverProblem(draft.server, draft.port)
end

local function save(view: views.View, draft: views.ServerDraft)
  local one = draft.server
  draft.isChecked = true

  if problemOf(draft) then
    view.handlers.draw()
    return
  end

  one.port = tonumber(draft.port)

  if draft.isNew then
    one.id = book.newId(view.state.book.servers, one.hosts[1])
  end

  view.handlers.send("save_server", one)
  view.handlers.toggle(views.SERVERS)
  view.handlers.back()
end

function M.draw(view: views.View, draft: views.ServerDraft): { UiNode }
  local problem = if draft.isChecked then problemOf(draft) else nil
  local title = noctalia.tr(if draft.isNew then "server.new" else "server.edit")
  local children: { UiNode } = { header.page(title, view.handlers.back, account.trash(view, draft)) }
  table.insert(
    children,
    account.leaving(view, draft, draft.server.hosts[1] or "", function()
      view.handlers.send("remove_server", draft.server.id)
    end) :: any
  )
  local more: { UiNode } = {
    where(view, draft, problem),
    key(view, draft, problem),
    form.main("save", "check", noctalia.tr("button.save"), function()
      save(view, draft)
    end),
  }
  table.move(more, 1, #more, #children + 1, children)

  return children
end

return table.freeze(M)
