--!strict
-- The main page: a card for each account, of which one is open.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local form = require("../ui/form.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local tests = require("./tested.luau")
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
      name = "chevron-down",
      size = ARROW,
      color = rows.QUIET,
      rotation = view.turn(pass.id, isOpen),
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

-- The one of Noctalia fades out at its ends, and is hard to see on a color.
local function line(key: string, width: number, color: string): UiNode
  return ui.box({ key = key, width = width, height = 1, fill = style.tint(color, 0.35) })
end

-- Below a line, what this card was used for.
local function used(view: views.View, children: { UiNode }, one: book.Account)
  local found = uses.of(view.state.uses, one.id)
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
    table.insert(children, line("uses_start", view.inside, one.color))
    table.insert(children, blocks.list("uses", list, view.inside))
  end
end

-- The keys from A to Z. One key that does both is one row.
local function keys(view: views.View, one: book.Account): UiNode
  local signer = book.signer(one)
  local isShared = signer == one.key
  local role = noctalia.tr(if isShared then "key.both" else "key.login")
  local list: { blocks.Row } = { rows.key(view, `login:{one.id}`, rows.look("login"), one.key, role) }

  if signer and not isShared then
    local look = rows.look("signature")
    table.insert(list, rows.key(view, `signature:{one.id}`, look, signer, noctalia.tr("key.signature")))

    if string.lower(list[2].title) < string.lower(list[1].title) then
      list[1], list[2] = list[2], list[1]
    end
  end

  return blocks.list(`keys:{one.id}`, list, view.inside)
end

local function places(view: views.View, one: book.Account): UiNode
  local list: { blocks.Row } = {}

  for i, place in one.places do
    list[i] = {
      key = `place{i}`,
      look = rows.placeLook(view.state, place),
      title = address.text(place),
      value = rows.placeKind(view.state, place),
      tooltip = noctalia.tr("place.open"),
      onClick = function()
        view.handlers.open(`https://{place.host}/{place.path}`)
      end,
    }
  end

  return blocks.list(`places:{one.id}`, list, view.inside)
end

local function account(view: views.View, one: book.Account): { UiNode }
  local handlers = view.handlers
  local isBusy = client.isTesting(client.testsOf(view.state, one.id))
  local test = form.side(
    "test",
    if isBusy then "fingerprint" else "plug-connected",
    noctalia.tr(if isBusy then "button.testing" else "button.test"),
    function()
      handlers.send("test", one.id)
    end
  )
  test.props.enabled = not client.isTesting(view.state.tests)
  local children: { UiNode } = { keys(view, one), line("keys_end", view.inside, one.color), places(view, one) }
  used(view, children, one)
  local tested = tests.draw(view, one.id)

  if tested then
    table.insert(children, line("tests_start", view.inside, one.color))
    table.insert(children, tested)
  end

  table.insert(
    children,
    ui.row({ key = "buttons", width = view.inside, gap = style.GAP.icon }, {
      test,
      form.side("add", "plus", noctalia.tr("button.place"), function()
        handlers.addAddress("", one.id)
      end),
      form.side("edit", "pencil", noctalia.tr("button.edit"), function()
        handlers.editAccount(one.id)
      end),
    })
  )

  return children
end

local function passes(view: views.View): { Pass }
  local state = view.state
  local list: { Pass } = {}

  for i, one in state.book.accounts do
    list[i] = {
      id = one.id,
      look = rows.ofAccount(state, one),
      title = one.name,
      detail = one.mail,
      last = uses.of(state.uses, one.id)[1],
      inside = function()
        return account(view, one)
      end,
    }
  end

  return list
end

local function lastUse(view: views.View, use: uses.Use): UiNode
  local shown = view.state.book

  return blocks.stage({
    key = "last",
    width = view.width,
    look = rows.useLook(view.state, use),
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

  if #state.book.accounts == 0 then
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
