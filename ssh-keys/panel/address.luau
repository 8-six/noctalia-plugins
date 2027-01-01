--!strict
-- The page that gives an address to an account: what was typed, or a part of it.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local rows = require("./rows.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local ACCOUNTS_IN_LINE, ACCOUNT = 3, 72
local MOST_SCOPES = 3

local M = {}

local function quiet(key: string, words: string, width: number, color: string?): UiNode
  return label.quiet(words, { key = key, color = color, maxWidth = width, maxLines = 2 })
end

-- The address, and what holds it: the repository, its owner and the host.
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

-- The owner, unless only the host was given.
local function scope(view: views.View, found: address.Address): address.Address
  local list = scopes(found)

  for _, place in list do
    if address.depth(place) == (view.scope or math.min(1, address.depth(found))) then
      return place
    end
  end

  return list[#list]
end

local function accounts(view: views.View): UiNode
  local choices: { blocks.Choice } = {}

  for i, one in view.state.book.accounts do
    choices[i] = {
      key = one.id,
      look = rows.ofAccount(view.state, one),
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

local function add(view: views.View, one: book.Account, place: address.Address)
  local changed = table.clone(one)
  changed.places = table.clone(one.places)
  table.insert(changed.places, place)
  view.handlers.send("save_account", changed)
  view.handlers.back()
end

-- Who has the very same address.
local function holder(shown: book.Book, wanted: address.Address): book.Account?
  for _, one in shown.accounts do
    for _, place in one.places do
      if address.isSame(place, wanted) then
        return one
      end
    end
  end

  return nil
end

local function answer(view: views.View, children: { UiNode }, found: address.Address)
  local shown = view.state.book
  local place = scope(view, found)
  local target: book.Account? = book.find(shown.accounts, view.target)
  local pills: { blocks.Pill } = {}

  for i, one in scopes(found) do
    local kind = text.kindOf(view.state.profiles, one)
    pills[i] = { value = tostring(address.depth(one)), name = noctalia.tr(`place.{kind}`) }
  end

  if #pills > 1 then
    table.insert(
      children,
      blocks.pills("scope", view.width, pills, tostring(address.depth(place)), function(value)
        view.scope = tonumber(value)
        view.handlers.draw()
      end)
    )
  end

  local has = holder(shown, place)

  if has then
    local words = noctalia.tr("address.taken", { place = address.text(place), account = has.name })
    table.insert(children, quiet("taken", words, view.width, "error"))
  elseif target then
    table.insert(
      children,
      form.main("save", "plus", noctalia.tr("address.add", { place = address.text(place) }), function()
        add(view, target, place)
      end)
    )
  end
end

function M.draw(view: views.View): { UiNode }
  local found = address.parse(view.query)
  local children: { UiNode } = {
    header.page(noctalia.tr("address.title"), view.handlers.back),
    accounts(view),
    ui.input({
      key = `address:{view.queryKey}`,
      value = view.query,
      placeholder = noctalia.tr("address.hint"),
      controlSize = "md",
      focus = true,
      onChange = function(words)
        view.handlers.type(words)
      end,
    }),
  }

  if found then
    answer(view, children, found)
  elseif string.find(view.query, "%S") then
    table.insert(children, quiet("invalid", noctalia.tr("address.invalid"), view.width, "error"))
  end

  return children
end

return table.freeze(M)
