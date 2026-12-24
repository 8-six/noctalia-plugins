--!strict
-- A name with a list to choose from at its side, or below it when the text is large.

local style = require("../ui/style.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local WIDTH = 160

local M = {}

function M.draw(
  key: string,
  title: string,
  detail: string?,
  labels: { string },
  position: number?, -- nil shows that nothing is chosen
  width: number,
  onPick: (number) -> ()
): UiNode
  local isStacked = style.isTextLarge()
  local room = if isStacked then width else width - WIDTH - SPACE.md
  local children = {
    ui.column({ key = "words", width = room, align = "start" }, {
      ui.label({ key = "title", text = title, maxWidth = room, maxLines = 2 }),
      ui.label({
        key = "detail",
        text = detail or "",
        fontSize = TYPE.mini,
        color = "on_surface_variant",
        maxWidth = room,
        maxLines = 2,
        visible = detail ~= nil,
      }),
    }),
    ui.column({ key = "select", width = if isStacked then width else WIDTH, align = "stretch" }, {
      ui.select({
        options = labels,
        selectedIndex = if position then position - 1 else -1,
        placeholder = noctalia.tr("unknown"),
        controlSize = "sm",
        onChange = function(index)
          local picked = (tonumber(index) or -1) + 1

          if labels[picked] and picked ~= position then
            onPick(picked)
          end
        end,
      }),
    }),
  }

  if isStacked then
    return ui.column({ key = key, gap = SPACE.xs, align = "start" }, children)
  end

  return ui.row({ key = key, gap = SPACE.md, align = "center" }, children)
end

return table.freeze(M)
