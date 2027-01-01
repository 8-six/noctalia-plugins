--!strict
-- The page that says which key an address gets, and gives a new address to an account.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local ACCOUNTS_IN_LINE, ACCOUNT = 3, 72
local MOST_SCOPES = 3

local M = {}

local function quiet(key: string, words: string, width: number, color: string?): UiNode
  return label.quiet(words, { key = key, color = color, maxWidth = width, maxLines = 2 })
end

local function clone(view: views.View, found: address.Address): blocks.StageButton
  local isCopied = view.copied == "clone"

  return {
    key = "clone",
    glyph = if isCopied then "check" else "copy",
    words = noctalia.tr(if isCopied then "key.copied" else "button.clone"),
    onClick = function()
      view.handlers.copy("clone", `git clone {address.remote(found)}`)
    end,
  }
end

local function ofAccount(view: views.View, found: address.Address, one: book.Account): UiNode
  local buttons: { blocks.StageButton } = {
    {
      key = "test",
      glyph = "plug-connected",
      words = noctalia.tr("button.test"),
      onClick = function()
        view.handlers.test("account", one.id)
      end,
    },
    {
      key = "edit",
      glyph = "pencil",
      words = noctalia.tr("button.edit"),
      onClick = function()
        view.handlers.editAccount(one.id)
      end,
    },
  }

  if address.depth(found) > 1 then
    table.insert(buttons, 1, clone(view, found))
  end

  return blocks.stage({
    key = "answer",
    width = view.width,
    look = rows.ofAccount(one),
    title = one.name,
    detail = `{text.keyName(view.state.book, one.key)} · {one.mail}`,
  }, one.color, { blocks.stageButtons(view.width, one.color, buttons) })
end

local function ofServer(view: views.View, host: string, one: book.Server): UiNode
  local color = "primary"

  return blocks.stage(
    {
      key = "answer",
      width = view.width,
      look = rows.look("server"),
      title = host,
      detail = text.keyName(view.state.book, one.key),
    },
    color,
    {
      blocks.stageButtons(view.width, color, {
        {
          key = "test",
          glyph = "plug-connected",
          words = noctalia.tr("button.test"),
          onClick = function()
            view.handlers.send("test_host", host)
            view.handlers.show("tests")
          end,
        },
        {
          key = "edit",
          glyph = "pencil",
          words = noctalia.tr("button.edit"),
          onClick = function()
            view.handlers.editServer(one.id)
          end,
        },
      }),
    }
  )
end

-- The address, and what holds it: the repository, the organization and the host.
local function scopes(found: address.Address): { address.Address }
  local list: { address.Address } = {}
  local names: { string } = if found.path == "" then {} else string.split(found.path, "/")

  for depth = math.min(#names, MOST_SCOPES - 1), 0, -1 do
    local place: address.Address = { host = found.host, path = "", user = found.user, port = found.port }
    place.path = table.concat(names, "/", 1, depth)
    table.insert(list, place)
  end

  return list
end

-- An organization, unless only the host was given.
local function scope(view: views.View, found: address.Address): address.Address
  local list = scopes(found)

  for _, place in list do
    if address.depth(place) == (view.scope or math.min(1, address.depth(found))) then
      return place
    end
  end

  return list[#list]
end

local function add(view: views.View, one: book.Account, place: address.Address)
  local changed = table.clone(one)
  changed.places = table.clone(one.places)
  table.insert(changed.places, place)
  view.handlers.send("save_account", changed)
end

local function accounts(view: views.View): UiNode
  local choices: { blocks.Choice } = {}

  for i, one in view.state.book.accounts do
    choices[i] = {
      key = one.id,
      look = rows.ofAccount(one),
      name = one.name,
      isOn = view.target == one.id,
      onClick = function()
        view.target = one.id
        view.handlers.draw()
      end,
    }
  end

  return blocks.choices("accounts", view.width, ACCOUNT, ACCOUNTS_IN_LINE, choices)
end

local function nobody(view: views.View, found: address.Address): { UiNode }
  local handlers, shown = view.handlers, view.state.book
  local place = scope(view, found)
  local target: book.Account? = book.find(shown.accounts, view.target)
  local almost = book.almost(shown, found)
  local pills: { blocks.Pill } = {}

  for i, one in scopes(found) do
    pills[i] = { value = tostring(address.depth(one)), name = text.place(one) }
  end

  local children: { UiNode } = {
    blocks.stage({
      key = "answer",
      width = view.width,
      look = rows.look("no_rule"),
      title = noctalia.tr("find.none"),
      detail = noctalia.tr(`policy.{shown.choices.policy}.detail`),
    }, nil, {}),
  }

  if almost then
    table.insert(
      children,
      quiet("almost", noctalia.tr("find.almost", { rule = address.text(almost) }), view.width, "error")
    )
  end

  if #pills > 1 then
    table.insert(
      children,
      blocks.pills("scope", view.width, pills, tostring(address.depth(place)), function(value)
        view.scope = tonumber(value)
        handlers.draw()
      end)
    )
  end

  if #shown.accounts > 0 then
    table.insert(children, accounts(view))
  end

  if target then
    local words = noctalia.tr("find.use", { account = target.name, place = address.text(place) })
    table.insert(
      children,
      form.main("use", "check", words, function()
        add(view, target, place)
      end)
    )
  end

  local others: { UiNode } = {
    form.side("account", "user-plus", noctalia.tr("button.account"), function()
      handlers.editAccount(nil, place)
    end),
  }

  if found.path == "" then
    table.insert(
      others,
      form.side("server", "server", noctalia.tr("button.server"), function()
        handlers.editServer(nil, found.host)
      end)
    )
  end

  table.insert(children, ui.row({ key = "others", gap = style.GAP.icon }, others))

  return children
end

function M.draw(view: views.View): { UiNode }
  local shown = view.state.book
  local found = address.parse(view.query)
  local children: { UiNode } = {
    header.page(noctalia.tr("find.title"), view.handlers.back),
    ui.input({
      key = `find:{view.queryKey}`,
      value = view.query,
      placeholder = noctalia.tr("find.hint"),
      controlSize = "md",
      focus = true,
      onChange = function(words)
        view.handlers.type(words)
      end,
    }),
  }

  if found == nil then
    if string.find(view.query, "%S") then
      table.insert(children, quiet("invalid", noctalia.tr("find.invalid"), view.width, "error"))
    end

    return children
  end

  local one = book.accountFor(shown, found)
  local server = if one == nil and found.path == "" then book.serverFor(shown, found.host) else nil
  table.insert(children, quiet("address", address.text(found), view.width))

  if one then
    table.insert(children, ofAccount(view, found, one))
  elseif server then
    table.insert(children, ofServer(view, found.host, server))
  else
    local more = nobody(view, found)
    table.move(more, 1, #more, #children + 1, children)
  end

  return children
end

return table.freeze(M)
