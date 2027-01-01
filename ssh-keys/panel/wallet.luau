--!strict
-- The main page: a card for each account and one for the servers, of which one is open.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local form = require("../ui/form.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local uses = require("../lib/uses.luau")
local views = require("./view.luau")

type Pass = {
  id: string,
  look: blocks.Look,
  title: string,
  detail: string,
  last: uses.Use?,
  inside: () -> { UiNode },
}

local GAP, ARROW = style.GAP.block, 16
local TIME = 62
local FILLS = {
  tinted = { open = 0.16, shut = 0.08, lit = 0.13 },
  outline = { open = 0, shut = 0, lit = 0.08 },
}

local M = {}

local function paint(node: UiNode, color: string, isOpen: boolean): lit.Look
  local config = style.config()

  if config.cardFill == "plain" then
    node.props.fill, node.props.border = style.cardFill(), style.border()
    return style.cardLit()
  end

  local fills = if config.cardFill == "outline" then FILLS.outline else FILLS.tinted
  node.props.fill = style.tint(color, if isOpen then fills.open else fills.shut)
  node.props.border = style.tint(color, if isOpen then 1 else 0.35)

  return { fill = style.tint(color, fills.lit), border = style.tint(color, 0.7) }
end

local function heading(view: views.View, pass: Pass, isOpen: boolean): UiNode
  local time = if pass.last and style.config().hasTimes then text.age(pass.last.at) else nil
  local taken = if time then style.text(TIME) + GAP else 0
  local children: { UiNode } = {
    blocks.mark(pass.look, blocks.MARK),
    blocks.words(pass.title, pass.detail, view.inside - blocks.MARK - ARROW - 2 * GAP - taken),
  }

  if time then
    table.insert(children, label.cell(style.text(TIME), "end", label.quiet(time, { key = "time" })))
  end

  table.insert(
    children,
    ui.glyph({
      key = "arrow",
      name = if isOpen then "chevron-up" else "chevron-down",
      size = ARROW,
      color = rows.QUIET,
    })
  )

  return ui.row({ key = "top", width = view.inside, gap = GAP, align = "center" }, children)
end

local function card(view: views.View, pass: Pass): UiNode
  local isOpen = view.opened == pass.id
  local top = heading(view, pass, isOpen)
  local children: { UiNode } = { top }

  local function toggle()
    view.handlers.toggle(pass.id)
  end

  if isOpen then
    local inside = pass.inside()
    table.move(inside, 1, #inside, 2, children)
    top.props.onClick = toggle
  end

  local node = ui.column({
    key = `pass:{pass.id}`,
    width = view.width,
    padding = style.GAP.card,
    gap = style.SPACE.md,
    radius = style.radius(style.RADIUS.xl),
    align = "start",
    onClick = if isOpen then nil else toggle,
  }, children)
  local look = paint(node, pass.look.color, isOpen)

  return if isOpen then node else lit.on(`pass:{pass.id}`, node, look)
end

-- Below a line, what this card was used for.
local function used(view: views.View, children: { UiNode }, found: { uses.Use })
  local most = math.min(#found, style.config().usesInCards)
  local list: { blocks.Row } = {}

  for i = 1, most do
    local use = found[i]
    list[i] = {
      key = `use{i}`,
      look = rows.look("history"),
      title = `{use.name} · {string.lower(text.what(use))}`,
      value = text.age(use.at),
    }
  end

  if most > 0 then
    table.insert(
      children,
      ui.column({ key = "line", width = view.inside, align = "stretch" }, { ui.separator({ key = "line" }) })
    )
    table.insert(children, blocks.list("uses", list, view.inside))
  end
end

local function buttons(view: views.View, nodes: { UiNode }): UiNode
  return ui.row({ key = "buttons", width = view.inside, gap = style.GAP.icon }, nodes)
end

local function account(view: views.View, one: book.Account): { UiNode }
  local handlers, signer = view.handlers, book.signer(one)
  local isShared = signer == one.key
  local role = noctalia.tr(if isShared then "key.both" else "key.login")
  local list: { blocks.Row } = { rows.key(view, `login:{one.id}`, rows.look("login"), one.key, role) }

  if signer and not isShared then
    local look = rows.look("signature")
    table.insert(list, rows.key(view, `signature:{one.id}`, look, signer, noctalia.tr("key.signature")))
  end

  for i, place in one.places do
    table.insert(list, {
      key = `place{i}`,
      look = rows.placeLook(place),
      title = address.text(place),
      value = text.place(place),
      tooltip = noctalia.tr("place.open"),
      onClick = function()
        handlers.open(`https://{place.host}/{place.path}`)
      end,
    })
  end

  local children: { UiNode } = { blocks.list(`account:{one.id}`, list, view.inside) }
  used(view, children, uses.of(view.state.uses, "account", one.id))
  table.insert(
    children,
    buttons(view, {
      form.side("test", "plug-connected", noctalia.tr("button.test"), function()
        handlers.test("account", one.id)
      end),
      form.side("add", "plus", noctalia.tr("button.place"), function()
        handlers.search("", one.id)
      end),
      form.side("edit", "pencil", noctalia.tr("button.edit"), function()
        handlers.editAccount(one.id)
      end),
    })
  )

  return children
end

local function servers(view: views.View): { UiNode }
  local handlers, shown = view.handlers, view.state.book
  local children: { UiNode } = {}
  local list: { blocks.Row } = {}

  for i, one in shown.servers do
    local isGone = rows.isGone(view, one.key)
    list[i] = {
      key = one.id,
      look = rows.look("server"),
      title = text.hosts(one),
      value = if isGone then noctalia.tr("key.missing") else text.keyName(shown, one.key),
      valueColor = if isGone then "error" else nil,
      tooltip = noctalia.tr("button.edit"),
      onClick = function()
        handlers.editServer(one.id)
      end,
    }
  end

  if #list > 0 then
    table.insert(children, blocks.list("servers", list, view.inside))
  end

  used(view, children, uses.of(view.state.uses, "server"))
  local actions: { UiNode } = {}

  if #list > 0 then
    table.insert(
      actions,
      form.side("test", "plug-connected", noctalia.tr("button.test"), function()
        handlers.test("server")
      end)
    )
  end

  table.insert(
    actions,
    form.side("add", "plus", noctalia.tr("button.server"), function()
      handlers.editServer()
    end)
  )
  table.insert(children, buttons(view, actions))

  return children
end

local function passes(view: views.View): { Pass }
  local state = view.state
  local list: { Pass } = {}

  for i, one in state.book.accounts do
    list[i] = {
      id = one.id,
      look = rows.ofAccount(one),
      title = one.name,
      detail = one.mail,
      last = uses.of(state.uses, "account", one.id)[1],
      inside = function()
        return account(view, one)
      end,
    }
  end

  if style.config().hasServers then
    local count = 0

    for _, one in state.book.servers do
      count += #one.hosts
    end

    table.insert(list, {
      id = views.SERVERS,
      look = rows.look("server", style.config().serversColor),
      title = noctalia.tr("servers.title"),
      detail = if count == 0 then noctalia.tr("servers.none") else noctalia.trp("servers.count", count),
      last = uses.of(state.uses, "server")[1],
      inside = function()
        return servers(view)
      end,
    })
  end

  return list
end

local function lastUse(view: views.View, use: uses.Use): UiNode
  local shown = view.state.book

  return blocks.stage({
    key = "last",
    width = view.width,
    look = rows.useLook(shown, use),
    title = use.name,
    detail = `{text.what(use)} · {text.usedKey(shown, use)} · {text.age(use.at)}`,
    onClick = function()
      view.handlers.show("recent")
    end,
  }, style.config().lastUseColor, {})
end

local function recent(view: views.View, most: number): UiNode
  local list: { blocks.Row } = {}

  for i = 1, math.min(#view.state.uses, most) do
    local use = view.state.uses[i]
    list[i] = rows.use(view, `use{i}`, use, text.age(use.at))
  end

  return form.card("recent", noctalia.tr("recent.title"), nil, {
    words = noctalia.tr("recent.all"),
    onClick = function()
      view.handlers.show("recent")
    end,
  }, { blocks.list("recent", list, view.inside) })
end

-- Before the first account: the keys that there are.
function M.first(view: views.View): { UiNode }
  local found, handlers = view.state.book.keys, view.handlers
  local list: { blocks.Row } = {}

  for i, key in found do
    list[i] = rows.key(view, `key:{key.blob}`, rows.look("login"), key.blob, string.gsub(key.kind, "^ssh%-", ""))
  end

  local children: { UiNode } = {
    blocks.stage(
      {
        key = "first",
        width = view.width,
        look = { glyph = "user-plus", color = rows.QUIET },
        title = noctalia.tr("first.title"),
        detail = noctalia.trp("first.keys", #found),
      },
      nil,
      {
        ui.row({ key = "buttons", width = view.width - 32, gap = style.GAP.icon }, {
          form.side("account", "plus", noctalia.tr("button.account"), function()
            handlers.editAccount()
          end),
          form.side("server", "server", noctalia.tr("button.server"), function()
            handlers.editServer()
          end),
        }),
      }
    ),
  }

  if #list > 0 then
    table.insert(
      children,
      form.card("keys", noctalia.tr("keys.title"), #list, nil, { blocks.list("keys", list, view.inside) })
    )
  end

  return children
end

function M.draw(view: views.View): { UiNode }
  local config, state = style.config(), view.state
  local children: { UiNode } = {}

  if #state.book.accounts == 0 and #state.book.servers == 0 then
    return M.first(view)
  end

  if config.hasLastUse and state.uses[1] then
    table.insert(children, lastUse(view, state.uses[1]))
  end

  for _, pass in passes(view) do
    table.insert(children, card(view, pass))
  end

  if config.recentUses > 0 and #state.uses > 0 then
    table.insert(children, recent(view, config.recentUses))
  end

  return children
end

return table.freeze(M)
