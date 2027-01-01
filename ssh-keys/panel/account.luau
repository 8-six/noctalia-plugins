--!strict
-- The page that makes or changes an account.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local lit = require("../shared/lit.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SWATCH, SWATCH_GAP = 26, 8
local DROP = 24
local LETTERS, MOST_LETTERS = 76, 3

local M = {}

-- The draft is what the page edits, so it is the one table that changes here.
local function field(view: views.View, draft: views.AccountDraft, name: string, problem: string?): UiNode
  local one = draft.account :: any

  return form.field(
    name,
    noctalia.tr(`account.{name}`),
    form.input(`{draft.serial}:{name}`, one[name], noctalia.tr(`account.{name}_hint`), function(words)
      one[name] = words
      view.handlers.draw()
    end),
    view.inside,
    if problem == name then noctalia.tr(`missing.{name}`) else nil
  )
end

local function keyNames(view: views.View): ({ string }, { string })
  local names: { string }, blobs: { string } = {}, {}

  for i, key in view.state.book.keys do
    names[i], blobs[i] = text.keyName(view.state.book, key.blob), key.blob
  end

  return names, blobs
end

local function keys(view: views.View, draft: views.AccountDraft, problem: string?): UiNode
  local one, draw = draft.account, view.handlers.draw
  local names, blobs = keyNames(view)
  local signNames = { noctalia.tr("signs.same"), noctalia.tr("signs.none") }
  local signs = { book.SAME, book.NONE }
  table.move(names, 1, #names, 3, signNames)
  table.move(blobs, 1, #blobs, 3, signs)

  return form.card("keys", noctalia.tr("keys.title"), nil, nil, {
    form.field(
      "key",
      noctalia.tr("key.login"),
      form.select(names, table.find(blobs, one.key), noctalia.tr("key.pick"), view.inside, function(index)
        one.key = blobs[index]
        draw()
      end),
      view.inside,
      if problem == "key" then noctalia.tr("missing.key") else nil
    ),
    form.field(
      "signs",
      noctalia.tr("key.signature"),
      form.select(signNames, table.find(signs, one.signs), "", view.inside, function(index)
        one.signs = signs[index]
        draw()
      end),
      view.inside
    ),
  })
end

-- What is typed there counts when the page is saved, too.
local function addPlace(draft: views.AccountDraft): boolean
  if not string.find(draft.place, "%S") then
    return true
  end

  local found = address.parse(draft.place)
  draft.placeProblem = found == nil

  if found == nil then
    return false
  end

  local isNew = true

  for _, place in draft.account.places do
    isNew = isNew and not address.isSame(place, found)
  end

  if isNew then
    table.insert(draft.account.places, found)
  end

  draft.place, draft.cleared = "", draft.cleared + 1

  return true
end

local function drop(key: string, onClick: () -> ()): UiNode
  return lit.on(
    key,
    ui.column({
      key = key,
      width = DROP,
      height = DROP,
      radius = style.softened(style.RADIUS.md),
      align = "center",
      justify = "center",
      tooltip = noctalia.tr("button.remove"),
      onClick = onClick,
    }, { ui.glyph({ key = "glyph", name = "x", size = 14, color = "on_surface_variant" }) })
  )
end

local function places(view: views.View, draft: views.AccountDraft, problem: string?): UiNode
  local one, draw = draft.account, view.handlers.draw
  local list: { blocks.Row } = {}

  for i, place in one.places do
    list[i] = {
      key = `place{i}`,
      look = rows.placeLook(view.state, place),
      title = address.text(place),
      value = rows.placeKind(view.state, place),
      ending = drop(`drop{i}`, function()
        table.remove(one.places, i)
        draw()
      end),
    }
  end

  local wrong = if draft.placeProblem
    then noctalia.tr("address.invalid")
    elseif problem == "places" then noctalia.tr("missing.places")
    else nil
  local children: { UiNode } = {}

  if #list > 0 then
    table.insert(children, blocks.list("places", list, view.inside))
  end

  table.insert(
    children,
    form.field(
      "place",
      noctalia.tr("account.place"),
      form.input(`{draft.serial}:place{draft.cleared}`, draft.place, noctalia.tr("address.hint"), function(words)
        draft.place = words
      end, function()
        addPlace(draft)
        draw()
      end),
      view.inside,
      wrong
    )
  )

  return form.card("places", noctalia.tr("places.title"), #list, nil, children)
end

local function ink(fill: string): string
  return if fill == "surface_container_high" then "on_surface" else style.ink(fill)
end

local function swatch(key: string, fill: string, glyph: string?, isOn: boolean, tip: string, onClick: () -> ()): UiNode
  return lit.on(
    `swatch:{key}`,
    ui.column({
      key = key,
      width = SWATCH,
      height = SWATCH,
      radius = style.round(SWATCH),
      fill = fill,
      border = if isOn then "on_surface" else "outline_variant",
      borderWidth = if isOn then 2 else 1,
      align = "center",
      justify = "center",
      tooltip = tip,
      onClick = onClick,
    }, {
      ui.glyph({ key = "glyph", name = glyph or "check", size = 14, color = ink(fill), visible = glyph ~= nil }),
    }),
    { border = "on_surface" }
  )
end

local function colors(view: views.View, draft: views.AccountDraft): UiNode
  local one, draw = draft.account, view.handlers.draw
  local isOwn = table.find(book.COLORS, one.color) == nil
  local nodes: { UiNode } = {}

  for _, color in book.COLORS do
    local isOn = color == one.color
    table.insert(
      nodes,
      swatch(color, color, if isOn then "check" else nil, isOn, noctalia.tr(`color.{color}`), function()
        one.color = color
        draw()
      end)
    )
  end

  table.insert(
    nodes,
    swatch(
      "own",
      if isOwn then one.color else "surface_container_high",
      "color-picker",
      isOwn,
      noctalia.tr("color.own"),
      function()
        noctalia.openColorPicker(if isOwn then one.color else "", function(chosen)
          if chosen then
            one.color = string.lower(string.sub(chosen, 1, 7))
            draw()
          end
        end)
      end
    )
  )

  return ui.row({ key = "colors", gap = SWATCH_GAP, align = "center" }, nodes)
end

local function look(view: views.View, draft: views.AccountDraft): UiNode
  local one, draw = draft.account, view.handlers.draw
  local wide = view.inside - LETTERS - style.GAP.block
  local children: { UiNode } = {
    ui.row({ key = "what", width = view.inside, gap = style.GAP.block, align = "center" }, {
      blocks.mark(rows.ofAccount(view.state, one), 44),
      colors(view, draft),
    }),
    ui.row({ key = "words", gap = style.GAP.block, align = "start" }, {
      form.field(
        "letters",
        noctalia.tr("look.letters"),
        form.input(`{draft.serial}:letters`, one.letters, text.letters(one), function(words)
          local last = utf8.offset(words, MOST_LETTERS + 1)
          one.letters = if last then string.sub(words, 1, last - 1) else words
          draw()
        end),
        LETTERS
      ),
      form.field(
        "glyph",
        noctalia.tr("look.glyph"),
        form.input(`{draft.serial}:glyph`, one.glyph, noctalia.tr("look.glyph_hint"), function(words)
          one.glyph = if string.find(words, "^[%w%-]*$") then words else ""
          draw()
        end),
        wide
      ),
    }),
  }

  if style.config().hasPhotos then
    table.insert(
      children,
      form.switch("photo", not one.hidesPhoto, view.inside, function(isOn)
        one.hidesPhoto = not isOn
        draw()
      end)
    )
  end

  return form.card("look", noctalia.tr("look.title"), nil, nil, children)
end

local function save(view: views.View, draft: views.AccountDraft)
  local isPlaced = addPlace(draft)
  draft.isChecked = true

  if isPlaced and book.accountProblem(draft.account) == nil then
    if draft.isNew then
      draft.account.id = book.newId(view.state.book.accounts, draft.account.name)
    end

    view.handlers.send("save_account", draft.account)
    view.handlers.toggle(draft.account.id)
    view.handlers.back()
  else
    view.handlers.draw()
  end
end

-- The first click asks, and the second one does it.
local function leaving(view: views.View, draft: views.AccountDraft, name: string, onRemove: () -> ()): UiNode?
  if not draft.isLeaving then
    return nil
  end

  return ui.row({ key = "leaving", gap = style.GAP.icon }, {
    form.side("keep", "x", noctalia.tr("button.keep"), function()
      draft.isLeaving = false
      view.handlers.draw()
    end),
    ui.button({
      key = "remove",
      glyph = "trash",
      text = noctalia.tr("button.remove_name", { name = name }),
      variant = "destructive",
      controlSize = "sm",
      fontSize = style.TYPE.dense,
      contentAlign = "center",
      flexGrow = 1,
      onClick = function()
        onRemove()
        view.handlers.back()
      end,
    }),
  })
end

local function trash(view: views.View, draft: views.AccountDraft): { UiNode }
  if draft.isNew then
    return {}
  end

  return {
    header.button("trash", "trash", noctalia.tr("button.remove"), function()
      draft.isLeaving = not draft.isLeaving
      view.handlers.draw()
    end),
  }
end

function M.draw(view: views.View, draft: views.AccountDraft): { UiNode }
  local one = draft.account
  local problem = if draft.isChecked then book.accountProblem(one) else nil
  local title = if draft.isNew then noctalia.tr("account.new") else noctalia.tr("account.edit")
  local children: { UiNode } = { header.page(title, view.handlers.back, trash(view, draft)) }
  table.insert(
    children,
    leaving(view, draft, one.name, function()
      view.handlers.send("remove_account", one.id)
    end) :: any
  )
  local more: { UiNode } = {
    form.card("who", noctalia.tr("account.title"), nil, nil, {
      field(view, draft, "name", problem),
      field(view, draft, "author", problem),
      field(view, draft, "mail", problem),
    }),
    keys(view, draft, problem),
    places(view, draft, problem),
    look(view, draft),
    form.main("save", "check", noctalia.tr("button.save"), function()
      save(view, draft)
    end),
  }
  table.move(more, 1, #more, #children + 1, children)

  return children
end

return table.freeze(M)
