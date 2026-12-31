--!strict
-- What to change in the requests that pass: the rules, and the form of one.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local picker = require("./picker.luau")
local rows = require("../ui/rows.luau")
local rules = require("../lib/rules.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local ROW, HITS = 44, 72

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

-- A click on it edits it.
local function item(view: views.View, rule: rules.Rule, width: number, actions: Actions): rows.Item
  local hits = view.session.hits[rule.id] or 0
  local room = width - style.text(HITS) - 3 * style.CONTROL.sm

  return rows.item(
    `rule{rule.id}`,
    style.text(ROW),
    {
      ui.column({ key = "words", align = "start" }, {
        label.value(noctalia.tr(`rules.title.{rule.kind}`), {
          key = "name",
          color = if rule.isOn then nil else "on_surface_variant",
          maxWidth = room,
        }),
        label.quiet(detailOf(rule), { key = "detail", fontFamily = style.FONT, maxWidth = room }),
      }),
      kit.space(),
      label.quiet(if hits > 0 then noctalia.trp("rules.hits", hits) else "", { key = "hits" }),
      kit.icon("remove", "trash", noctalia.tr("rules.remove"), function()
        rules.remove(view.state.rules, rule.id)
        actions.keep()
      end),
      ui.toggle({
        key = "toggle",
        checked = rule.isOn,
        onChange = function(value)
          rule.isOn = value == "true"
          actions.keep()
        end,
      }),
    },
    false,
    function()
      actions.edit(rule)
    end
  )
end

function M.draw(view: views.View, height: number, actions: Actions): { views.Part }
  local items: { rows.Item } = {}

  for i, rule in view.state.rules do
    items[i] = item(view, rule, view.width, actions)
  end

  local children = {
    kit.row("top", {
      kit.button({
        key = "add",
        text = noctalia.tr("rules.add"),
        variant = "primary",
        onClick = function()
          actions.edit(rules.new("block", ""))
        end,
      }),
      kit.space(),
      label.quiet(noctalia.tr("rules.note"), {
        key = "note",
        maxWidth = view.width * 0.6,
        visible = #items > 0 and view.session.capture.state ~= "on",
      }),
    }),
  }

  if #items > 0 then
    table.insert(children, rows.list("rules", view.width, height - style.CONTROL.sm - style.SPACE.sm, items))
  end

  return { { key = "rules", children = children, gap = style.SPACE.sm } }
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

function M.form(view: views.View, actions: Actions): views.Part
  local rule = view.state.rule :: rules.Rule
  local width = view.width
  local names: { string } = {}

  for i, kind in rules.KINDS do
    names[i] = noctalia.tr(`rules.title.{kind}`)
  end

  local pick: picker.Pick = {
    key = "kind",
    width = width,
    names = names,
    ids = rules.KINDS :: any,
    chosen = rule.kind,
    onPick = function(id)
      view.update(function(state)
        rule.kind, rule.value, state.ruleMistake = id :: rules.Kind, "", nil
      end)
    end,
  }
  local children: { UiNode } = { picker.draw(view, pick) }
  table.insert(children, picker.choices(view, pick) :: any)
  table.insert(children, field(view, "match", width))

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

  return { key = "form", children = children, gap = style.GAP.card }
end

return table.freeze(M)
