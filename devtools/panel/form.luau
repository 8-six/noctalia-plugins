--!strict
-- The form of a profile: which browser or program, its flags, its proxy and its language.

local browsers = require("../lib/browsers.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local profiles = require("../lib/profiles.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

type Field = "name" | "binary" | "flags" | "proxy" | "language"

local M = {}

local function input(view: views.View, field: Field, width: number): UiNode
  local form = view.state.form :: any
  local mistake = view.state.mistake
  local isWrong = mistake == field or (mistake == "socks" and field == "proxy")

  return kit.field(
    field,
    noctalia.tr(`form.{field}`),
    ui.input({
      key = "input",
      value = form[field],
      placeholder = noctalia.tr(`form.{field}_example`),
      controlSize = "sm",
      onChange = function(typed)
        form[field] = typed
      end,
    }),
    width,
    if isWrong then noctalia.tr(`mistake.{mistake}`) else noctalia.tr(`form.{field}_hint`)
  )
end

local function browser(view: views.View, width: number): UiNode
  local form = view.state.form :: profiles.Profile
  local ids = {}
  local names = {}

  for i, found in view.session.browsers do
    ids[i], names[i] = found.id, found.name
  end

  table.insert(ids, browsers.CUSTOM)
  table.insert(names, noctalia.tr("browsers.other"))

  return kit.field(
    "browser",
    noctalia.tr("form.browser"),
    ui.select({
      key = "select",
      options = names,
      selectedIndex = (table.find(ids, form.browser) or #ids) - 1,
      controlSize = "sm",
      onChange = function(index)
        view.update(function()
          form.browser = ids[(tonumber(index) or 0) + 1] or browsers.CUSTOM
        end)
      end,
    }),
    width
  )
end

-- `save` checks the form, and says whether the browser opens next.
function M.draw(view: views.View, save: (opens: boolean) -> ()): UiNode
  local form = view.state.form :: profiles.Profile
  local width = style.inside(view.width)
  local half = (width - style.GAP.card) / 2

  local children: { UiNode } = {
    ui.row({ key = "first", gap = style.GAP.card, align = "start" }, {
      input(view, "name", half),
      browser(view, half),
    }),
  }

  if form.browser == browsers.CUSTOM then
    table.insert(children, input(view, "binary", width))
  end

  table.insert(children, input(view, "flags", width))
  table.insert(
    children,
    ui.row({ key = "second", gap = style.GAP.card, align = "start" }, {
      input(view, "proxy", half),
      input(view, "language", half),
    })
  )
  table.insert(
    children,
    kit.row("capture", {
      ui.toggle({
        key = "toggle",
        checked = form.isCaptured,
        onChange = function(value)
          view.update(function()
            form.isCaptured = value == "true"
          end)
        end,
      }),
      label.value(noctalia.tr("form.capture"), { key = "words", maxWidth = width / 2 }),
      kit.space(),
      kit.button({
        key = "save",
        text = noctalia.tr("form.save"),
        onClick = function()
          save(false)
        end,
      }),
      kit.button({
        key = "open",
        glyph = "player-play",
        text = noctalia.tr("form.open"),
        variant = "primary",
        onClick = function()
          save(true)
        end,
      }),
    })
  )

  return style.card("form", children, style.GAP.card)
end

return table.freeze(M)
