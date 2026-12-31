--!strict
-- One of several to choose, as a button that shows the choices under its row. A window that stays open beside others
-- cannot open the list of ui.select.

local kit = require("../ui/kit.luau")
local label = require("../shared/label.luau")
local rows = require("../ui/rows.luau")
local style = require("../ui/style.luau")
local views = require("./view.luau")

export type Pick = {
  key: string,
  width: number,
  names: { string },
  ids: { string },
  chosen: string,
  onPick: (id: string) -> (),
}

local MOST = 7 -- choices, before they scroll
local GLYPH, PADDING = 14, 10

local M = {}

-- The words stay at the left, which no button with a glyph at its end does.
function M.draw(view: views.View, pick: Pick): UiNode
  local isOpen = view.state.choosing == pick.key
  local position = table.find(pick.ids, pick.chosen) or 1

  return ui.row({ key = pick.key, width = pick.width }, {
    ui.button({
      key = "button",
      width = pick.width,
      text = pick.names[position],
      glyph = if isOpen then "chevron-up" else "chevron-down",
      variant = "outline",
      controlSize = "sm",
      fontSize = style.TYPE.dense,
      contentAlign = "start",
      onClick = function()
        view.update(function(state)
          state.choosing = if isOpen then nil else pick.key
        end)
      end,
    }),
  })
end

function M.height(pick: Pick): number
  return rows.lines(math.min(MOST, #pick.names))
end

-- For the line under the one that has the button. nil while it is closed.
function M.choices(view: views.View, pick: Pick): UiNode?
  if view.state.choosing ~= pick.key then
    return nil
  end

  local items: { rows.Item } = {}

  for i, id in pick.ids do
    items[i] = rows.item(
      `{pick.key}{id}`,
      rows.lines(1),
      {
        label.value(pick.names[i], { key = "name", fontSize = style.TYPE.dense }),
        kit.space(),
        ui.glyph({ key = "check", name = "check", size = GLYPH, visible = id == pick.chosen }),
      },
      false,
      function()
        view.update(function(state)
          state.choosing = nil
        end)
        pick.onPick(id)
      end
    )
  end

  return ui.column({
    key = `choices{pick.key}`,
    paddingH = PADDING,
    paddingV = style.SPACE.xs,
    radius = style.softened(style.RADIUS.md),
    fill = style.TRACK,
    align = "stretch",
  }, { rows.list("list", pick.width - 2 * PADDING, M.height(pick), items) })
end

return table.freeze(M)
