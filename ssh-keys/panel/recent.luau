--!strict
-- The page with what the keys were used for, by day.

local blocks = require("../ui/blocks.luau")
local form = require("../ui/form.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local rows = require("./rows.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local uses = require("../lib/uses.luau")
local views = require("./view.luau")

local MOST_PILLS = 5 -- more have no room for their names

local M = {}

local function pills(view: views.View): { blocks.Pill }
  local list: { blocks.Pill } = { { value = views.ALL, name = noctalia.tr("recent.everyone") } }

  for _, one in view.state.book.accounts do
    table.insert(list, { value = one.id, name = one.name })
  end

  if #view.state.book.servers > 0 then
    table.insert(list, { value = views.SERVERS, name = noctalia.tr("servers.title") })
  end

  return list
end

local function filter(view: views.View): UiNode
  local list, pick = pills(view), view.handlers.filter

  if #list <= MOST_PILLS and not style.isTextLarge() then
    return blocks.pills("who", view.width, list, view.who, pick)
  end

  local names: { string } = {}
  local picked = 1

  for i, pill in list do
    names[i] = pill.name
    picked = if pill.value == view.who then i else picked
  end

  return form.select(names, picked, "", view.width, function(index)
    pick(list[index].value)
  end)
end

local function chosen(view: views.View): { uses.Use }
  if view.who == views.ALL then
    return view.state.uses
  elseif view.who == views.SERVERS then
    return uses.of(view.state.uses, "server")
  end

  return uses.of(view.state.uses, "account", view.who)
end

function M.draw(view: views.View): { UiNode }
  local found = chosen(view)
  local clear = header.button("clear", "trash", noctalia.tr("recent.clear"), function()
    view.handlers.send("clear_uses")
  end, #view.state.uses > 0)
  local children: { UiNode } = {
    header.page(noctalia.tr("recent.title"), view.handlers.back, { clear }),
    filter(view),
  }
  local day: string?, list = nil, {} :: { blocks.Row }

  local function close()
    if day then
      table.insert(children, form.card(`day:{day}`, day, nil, nil, { blocks.list(`day:{day}`, list, view.inside) }))
    end
  end

  for i, use in found do
    local name = text.day(use.at)

    if name ~= day then
      close()
      day, list = name, {}
    end

    table.insert(list, rows.use(view, `use{i}`, use, text.clock(use.at)))
  end

  close()

  if #found == 0 then
    local isOff = not view.state.book.choices.recordsUses
    table.insert(
      children,
      style.card("none", {
        label.quiet(noctalia.tr(if isOff then "recent.off" else "recent.none"), { key = "none", textAlign = "center" }),
      })
    )
  end

  return children
end

return table.freeze(M)
