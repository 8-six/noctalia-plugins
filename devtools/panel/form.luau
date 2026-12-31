--!strict
-- The form of a profile: which browser or program, its flags, its proxy and its language.

local browsers = require("../lib/browsers.luau")
local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local profiles = require("../lib/profiles.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

type Field = "name" | "binary" | "flags" | "proxy" | "language"
local HEIGHT = 560 -- of all the fields with their hints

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

-- The proxy, and beside it the saved ones to take it from.
local function proxy(view: views.View, width: number): UiNode
  local saved = view.state.proxies
  local form = view.state.form :: profiles.Profile

  if #saved == 0 then
    return input(view, "proxy", width)
  end

  local names = { noctalia.tr("form.saved") }
  local chosen = 1

  for i, own in saved do
    names[i + 1] = own.name
    chosen = if own.address == form.proxy then i + 1 else chosen
  end

  local half = (width - style.GAP.icon) / 2
  local typed = input(view, "proxy", half)
  typed.props.key = `proxy{chosen}` -- a field takes its value once

  return ui.row({ key = "proxies", width = width, gap = style.GAP.icon, align = "start" }, {
    typed,
    kit.field(
      "saved",
      noctalia.tr("form.saved_name"),
      ui.select({
        key = "select",
        options = names,
        selectedIndex = chosen - 1,
        controlSize = "sm",
        onChange = function(index)
          view.update(function()
            local own = saved[tonumber(index) or 0]
            form.proxy = if own then own.address else ""
          end)
        end,
      }),
      half
    ),
  })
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
function M.draw(view: views.View, save: (opens: boolean) -> ()): views.Part
  local form = view.state.form :: profiles.Profile
  local isTall = view.height < style.text(HEIGHT)
  local width = if isTall then kit.scrolled(view.width) else view.width
  local children: { UiNode } = { input(view, "name", width), browser(view, width) }

  if form.browser == browsers.CUSTOM then
    table.insert(children, input(view, "binary", width))
  end

  table.insert(children, input(view, "flags", width))
  table.insert(children, proxy(view, width))
  table.insert(children, input(view, "language", width))
  table.insert(
    children,
    kit.row("capture", {
      label.value(noctalia.tr("form.capture"), { key = "words", maxWidth = width * 0.8 }),
      kit.space(),
      ui.toggle({
        key = "toggle",
        checked = form.isCaptured,
        onChange = function(value)
          view.update(function()
            form.isCaptured = value == "true"
          end)
        end,
      }),
    })
  )
  table.insert(
    children,
    kit.row("save", {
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
        text = noctalia.tr("form.open"),
        variant = "primary",
        onClick = function()
          save(true)
        end,
      }),
    })
  )

  -- On a small screen, or with a large text.
  if isTall then
    children = { kit.scroll("fields", view.width, view.height, style.GAP.block, children) }
  end

  return { key = "form", children = children }
end

return table.freeze(M)
