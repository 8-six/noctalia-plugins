--!strict
-- The page with what goes for all accounts.

local blocks = require("../ui/blocks.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

local POLICIES = { "leave", "account", "block" }
local SWITCHES = {
  { key = "https", name = "rewritesHttps" },
  { key = "commits", name = "signsCommits" },
  { key = "tags", name = "signsTags" },
  { key = "uses", name = "recordsUses" },
  { key = "on", name = "isOn" },
}

local M = {}

local function policy(view: views.View): UiNode
  local choices, accounts = view.state.book.choices, view.state.book.accounts
  local pills: { blocks.Pill } = {}

  local function choose(name: string, value: any)
    view.handlers.send("choose", { name = name, value = value })
  end

  for i, one in POLICIES do
    pills[i] = { value = one, name = noctalia.tr(`policy.{one}.title`) }
  end

  local children: { UiNode } = {
    blocks.pills("policy", view.inside, pills, choices.policy, function(value)
      choose("policy", value)
    end),
  }

  if choices.policy == "account" then
    local names: { string } = {}
    local picked: number? = nil

    for i, one in accounts do
      names[i] = one.name
      picked = if one.id == choices.fallback then i else picked
    end

    table.insert(
      children,
      form.select(names, picked, noctalia.tr("policy.pick"), view.inside, function(index)
        choose("fallback", accounts[index].id)
      end)
    )
  end

  return form.card("policy", noctalia.tr("policy.title"), nil, nil, children)
end

local function switches(view: views.View): UiNode
  local choices = view.state.book.choices :: any
  local nodes: { UiNode } = {}

  for i, one in SWITCHES do
    if i > 1 then
      table.insert(nodes, ui.separator({ key = `line{i}` }))
    end

    table.insert(
      nodes,
      form.switch(one.key, choices[one.name], view.inside, function(isOn)
        view.handlers.send("choose", { name = one.name, value = isOn })
      end)
    )
  end

  return style.card("switches", nodes)
end

local function history(view: views.View): UiNode
  return style.card("history", {
    blocks.list("history", {
      {
        key = "recent",
        look = rows.look("history"),
        title = noctalia.tr("recent.title"),
        ending = ui.glyph({ key = "arrow", name = "chevron-right", size = 16, color = rows.QUIET }),
        onClick = function()
          view.handlers.show("recent")
        end,
      },
    }, view.inside),
  })
end

local function files(view: views.View): UiNode
  local list: { blocks.Row } = {}

  for i, link in view.state.links do
    list[i] = {
      key = link.path,
      look = {
        glyph = if string.find(link.path, "ssh", 1, true) then "terminal-2" else "git-branch",
        color = rows.QUIET,
      },
      title = link.path,
      value = noctalia.tr(if link.isLinked then "files.one" else "files.none"),
      tooltip = noctalia.tr("files.show"),
      onClick = function()
        view.handlers.reveal(link.path)
      end,
    }
  end

  return form.card("files", noctalia.tr("files.title"), nil, nil, { blocks.list("files", list, view.inside) })
end

function M.draw(view: views.View): { UiNode }
  return {
    header.page(noctalia.tr("choices.title"), view.handlers.back),
    policy(view),
    switches(view),
    history(view),
    files(view),
  }
end

return table.freeze(M)
