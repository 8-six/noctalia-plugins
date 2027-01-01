--!strict
-- The rows that more than one page shows.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local client = require("../lib/client.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local uses = require("../lib/uses.luau")
local views = require("./view.luau")

local QUIET = "on_surface_variant"
local COPY = 14
local DEFAULTS: { [string]: string } = {
  host = "world",
  user = "user",
  organization = "building",
  repository = "git-branch",
  login = "key",
  signature = "writing-sign",
  no_rule = "shield-lock",
  history = "history",
}
local LIKE: { [string]: string? } = { owner = "user", group = "organization" } -- kinds without an icon of their own

local M = { QUIET = QUIET }

function M.look(name: string, color: string?): blocks.Look
  return { glyph = style.glyph(name, DEFAULTS[name]), color = color or QUIET }
end

function M.ofAccount(state: client.State, one: book.Account): blocks.Look
  return {
    photo = if style.config().hasPhotos then client.photo(state, one) else nil,
    glyph = if one.glyph ~= "" then one.glyph else nil,
    letters = text.letters(one),
    color = one.color,
  }
end

function M.placeLook(state: client.State, place: address.Address): blocks.Look
  local kind = text.kindOf(state.profiles, place)

  return M.look(LIKE[kind] or kind)
end

function M.placeKind(state: client.State, place: address.Address): string
  return noctalia.tr(`place.{text.kindOf(state.profiles, place)}`)
end

-- A key that 1Password had once.
function M.isGone(view: views.View, blob: string): boolean
  return view.state.agent == "on" and table.find(view.state.visible, blob) == nil
end

-- A public key, which a click copies. `id` is one per panel.
function M.key(view: views.View, id: string, look: blocks.Look, blob: string, value: string): blocks.Row
  local key = book.keyOf(view.state.book, blob)
  local isCopied = view.copied == id
  local isGone = M.isGone(view, blob)
  local color: string? = if isCopied then style.GOOD elseif isGone then "error" else nil
  local words = if isCopied then "key.copied" elseif isGone then "key.missing" else nil

  return {
    key = id,
    look = look,
    title = text.keyName(view.state.book, blob),
    value = if words then noctalia.tr(words) else value,
    valueColor = color,
    tooltip = if key then noctalia.tr("key.copy") else nil,
    ending = ui.glyph({
      key = "copy",
      name = if isCopied then "check" else "copy",
      size = COPY,
      color = if isCopied then style.GOOD else QUIET,
      visible = key ~= nil,
    }),
    onClick = if key
      then function()
        view.handlers.copy(id, `{key.kind} {key.blob} {key.name}`)
      end
      else nil,
  }
end

function M.useLook(state: client.State, use: uses.Use): blocks.Look
  local one: book.Account? = if use.kind == "account" then book.find(state.book.accounts, use.id) else nil

  return if one then M.ofAccount(state, one) else M.look("no_rule")
end

-- One use on two lines. What had no rule offers to make one.
function M.use(view: views.View, key: string, use: uses.Use, when: string): blocks.Row
  local isFree = use.kind == "none"

  return {
    key = key,
    look = M.useLook(view.state, use),
    title = use.name,
    detail = `{text.what(use)} · {text.usedKey(view.state.book, use)}`,
    value = if isFree then noctalia.tr("use.make_rule") else when,
    valueColor = if isFree then "primary" else nil,
    tooltip = if isFree then when else nil,
    onClick = if isFree
      then function()
        view.handlers.addAddress(use.remote)
      end
      else nil,
  }
end

return table.freeze(M)
