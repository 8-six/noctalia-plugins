--!strict
-- The rows that more than one page shows.

local address = require("../lib/address.luau")
local blocks = require("../ui/blocks.luau")
local book = require("../lib/book.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local uses = require("../lib/uses.luau")
local views = require("./view.luau")

local QUIET = "on_surface_variant"
local COPY = 14
local GLYPHS = { "host", "organization" }
local DEFAULTS: { [string]: string } = {
  host = "world",
  organization = "building",
  repository = "git-branch",
  login = "key",
  signature = "writing-sign",
  server = "server",
  no_rule = "shield-lock",
  history = "history",
}

local M = { QUIET = QUIET }

function M.look(name: string, color: string?): blocks.Look
  return { glyph = style.glyph(name, DEFAULTS[name]), color = color or QUIET }
end

function M.ofAccount(one: book.Account): blocks.Look
  return {
    glyph = if one.glyph ~= "" then one.glyph else nil,
    letters = text.letters(one),
    color = one.color,
  }
end

function M.placeLook(place: address.Address): blocks.Look
  return M.look(GLYPHS[address.depth(place) + 1] or "repository")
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

function M.useLook(shown: book.Book, use: uses.Use): blocks.Look
  local one: book.Account? = if use.kind == "account" then book.find(shown.accounts, use.id) else nil

  if one then
    return M.ofAccount(one)
  end

  return if use.kind == "server" then M.look("server", style.config().serversColor) else M.look("no_rule")
end

-- One use on two lines. What had no rule offers to make one.
function M.use(view: views.View, key: string, use: uses.Use, when: string): blocks.Row
  local isFree = use.kind == "none"

  return {
    key = key,
    look = M.useLook(view.state.book, use),
    title = use.name,
    detail = `{text.what(use)} · {text.usedKey(view.state.book, use)}`,
    value = if isFree then noctalia.tr("use.make_rule") else when,
    valueColor = if isFree then "primary" else nil,
    tooltip = if isFree then when else nil,
    onClick = if isFree
      then function()
        view.handlers.search(use.remote)
      end
      else nil,
  }
end

return table.freeze(M)
