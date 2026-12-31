--!strict
-- What to change in the requests that pass: the rules, and the form of one.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rules = require("../lib/rules.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local GLYPH = 18
local GLYPHS: { [rules.Kind]: string } = {
  block = "ban",
  header = "heading",
  file = "replace",
  status = "bug",
  delay = "clock-pause",
  dns = "server-2",
}

export type Actions = {
  edit: (rule: rules.Rule) -> (),
  save: () -> (), -- the one of the form
  keep: () -> (), -- the list, after a change in it
}

local M = {}

local function detailOf(rule: rules.Rule): string
  if rule.value == "" then
    return rule.match
  end

  return `{rule.match} → {rule.value}{if rule.kind == "delay" then " ms" else ""}`
end

local function row(view: views.View, rule: rules.Rule, width: number, actions: Actions): UiNode
  local hits = view.session.hits[rule.id] or 0
  local state = if rule.isOn then noctalia.trp("rules.hits", hits) else noctalia.tr("rules.off")

  return style.card(`rule{rule.id}`, {
    ui.row({ key = "row", gap = style.GAP.block, align = "center" }, {
      ui.glyph({
        key = "glyph",
        name = GLYPHS[rule.kind],
        size = GLYPH,
        color = if rule.isOn then "primary" else "on_surface_variant",
      }),
      ui.column({ key = "words", gap = style.GAP.mark, align = "start" }, {
        label.value(noctalia.tr(`rules.title.{rule.kind}`), {
          key = "name",
          fontWeight = "semibold",
          maxWidth = width * 0.55,
        }),
        label.quiet(detailOf(rule), { key = "detail", fontFamily = style.FONT, maxWidth = width * 0.55 }),
      }),
      kit.space(),
      label.quiet(state, { key = "state", maxWidth = width * 0.2 }),
      ui.toggle({
        key = "toggle",
        checked = rule.isOn,
        onChange = function(value)
          rule.isOn = value == "true"
          actions.keep()
        end,
      }),
      kit.button({
        key = "edit",
        glyph = "pencil",
        tooltip = noctalia.tr("rules.edit"),
        onClick = function()
          actions.edit(rule)
        end,
      }),
      kit.button({
        key = "remove",
        glyph = "trash",
        tooltip = noctalia.tr("rules.remove"),
        onClick = function()
          rules.remove(view.state.rules, rule.id)
          actions.keep()
        end,
      }),
    }),
  })
end

function M.add(actions: Actions): UiNode
  return kit.button({
    key = "add",
    glyph = "plus",
    text = noctalia.tr("rules.add"),
    variant = "primary",
    onClick = function()
      actions.edit(rules.new("block", ""))
    end,
  })
end

function M.draw(view: views.View, height: number, actions: Actions): UiNode
  local list = view.state.rules

  if #list == 0 then
    return kit.empty(
      "adjustments",
      noctalia.tr("rules.empty"),
      noctalia.tr("rules.empty_detail"),
      view.width,
      height,
      M.add(actions)
    )
  end

  local width = kit.scrolled(view.width)
  local children: { UiNode } = {}

  for i, rule in list do
    children[i] = row(view, rule, style.inside(width), actions)
  end

  table.insert(children, label.quiet(noctalia.tr("rules.note"), { key = "note", maxWidth = width, maxLines = 2 }))

  return kit.scroll("rules", view.width, height, style.GAP.block, children)
end

local function field(view: views.View, name: "match" | "value", width: number): UiNode
  local rule = view.state.rule :: rules.Rule
  local mistake = view.state.ruleMistake
  local isWrong = mistake ~= nil and (mistake == "match") == (name == "match")

  local function words(part: string): string
    return if name == "match" then noctalia.tr(`rules.match.{part}`) else noctalia.tr(`rules.value.{rule.kind}.{part}`)
  end

  return kit.field(
    name,
    words("name"),
    ui.input({
      key = `input{rule.kind}`,
      value = (rule :: any)[name],
      placeholder = words("example"),
      controlSize = "sm",
      onChange = function(typed)
        (rule :: any)[name] = typed
      end,
    }),
    width,
    if isWrong then noctalia.tr(`rules.mistake.{mistake}`) else words("hint")
  )
end

function M.form(view: views.View, actions: Actions): UiNode
  local rule = view.state.rule :: rules.Rule
  local width = style.inside(view.width)
  local kinds: { UiNode } = {}

  for i, kind in rules.KINDS do
    kinds[i] = kit.choice(kind, noctalia.tr(`rules.kind.{kind}`), rule.kind == kind, function()
      view.update(function(state)
        rule.kind, rule.value, state.ruleMistake = kind, "", nil
      end)
    end)
  end

  local children: { UiNode } = {
    label.value(noctalia.tr(`rules.title.{rule.kind}`), { key = "title", fontWeight = "semibold", maxWidth = width }),
    ui.row({ key = "kinds", align = "center" }, kinds),
    field(view, "match", width),
  }

  if rule.kind ~= "block" then
    table.insert(children, field(view, "value", width))
  end

  table.insert(
    children,
    kit.row("save", {
      kit.space(),
      kit.button({ key = "save", text = noctalia.tr("form.save"), variant = "primary", onClick = actions.save }),
    })
  )

  return style.card("form", children, style.GAP.card)
end

return table.freeze(M)
