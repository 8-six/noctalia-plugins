--!strict
-- The page with what each button, or each touch, does. Two that belong together share a line.

local field = require("./field.luau")
local header = require("../shared/header.luau")
local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

type Group = { name: string, columns: { string }, presses: { string } }

local GAP = style.GAP.block
local NAME = 60 -- of how it is pressed

-- A slot is the name of the button and how it is pressed.
local GROUPS: { Group } = {
  { name = "volume", columns = { "minus", "plus" }, presses = { "tap", "hold" } },
  { name = "multi", columns = { "multi" }, presses = { "tap", "double", "triple", "quadruple", "hold" } },
  { name = "touches", columns = { "left", "right" }, presses = { "tap", "double", "triple", "hold" } },
}

local M = {}

local function choice(view: views.View, slot: string): UiNode
  local functions = view.current.features.functions
  local labels: { string } = {}

  for i, name in functions do
    labels[i] = noctalia.tr(`function.{name}`)
  end

  return field.select(labels, table.find(functions, view.current.state.keys[slot] or ""), function(picked)
    view.change("key", { slot = slot, ["function"] = functions[picked] })
  end)
end

local function cell(key: string, width: number, child: UiNode): UiNode
  return ui.column({ key = key, width = width, align = "stretch" }, { child })
end

local function group(view: views.View, found: Group): UiNode?
  local slots = view.current.features.keys
  local inside = style.inside(view.width)
  local isStacked = style.isTextLarge()
  local room = if isStacked then inside else inside - NAME - GAP
  local width = (room - (#found.columns - 1) * GAP) / #found.columns
  local lines: { UiNode } = {}

  for _, press in found.presses do
    local cells: { UiNode } = {}

    for _, column in found.columns do
      local slot = `{column}_{press}`

      if table.find(slots, slot) then
        table.insert(cells, cell(slot, width, choice(view, slot)))
      end
    end

    if #cells > 0 then
      local name =
        label.quiet(noctalia.tr(`press.{press}`), { key = "press", maxWidth = if isStacked then room else NAME })
      local controls = ui.row({ key = "controls", gap = GAP }, cells)

      table.insert(
        lines,
        if isStacked
          then ui.column({ key = press, gap = style.GAP.mark, align = "start" }, { name, controls })
          else ui.row({ key = press, gap = GAP, align = "center" }, { cell("name", NAME, name), controls })
      )
    end
  end

  if #lines == 0 then
    return nil
  end

  local top: UiNode

  if #found.columns == 1 then
    top = title.draw(noctalia.tr(`buttons.{found.name}`))
  else
    local names: { UiNode } = {}

    for i, column in found.columns do
      names[i] =
        cell(column, width, label.value(noctalia.tr(`buttons.{column}`), { fontWeight = "semibold", maxWidth = width }))
    end

    if not isStacked then
      table.insert(names, 1, cell("name", NAME, ui.spacer({})))
    end

    top = ui.row({ key = "title", gap = GAP }, names)
  end

  return style.card({ key = found.name }, { top, ui.column({ key = "lines", gap = style.SPACE.sm }, lines) })
end

function M.draw(view: views.View): { UiNode }
  local name = if text.isEarbuds(view.current) then "page.touches" else "page.buttons"
  local cards = {
    header.page(noctalia.tr(name), function()
      view.show("main")
    end),
  }

  local isTouchOn: boolean? = views.value(view, "touch")

  if isTouchOn ~= nil then
    table.insert(
      cards,
      style.card({ key = "touch" }, {
        field.switch("touch", isTouchOn, style.inside(view.width), function(isOn)
          view.change("touch", isOn)
        end),
      })
    )
  end

  for _, found in GROUPS do
    table.insert(cards, group(view, found) :: any)
  end

  return cards
end

return table.freeze(M)
