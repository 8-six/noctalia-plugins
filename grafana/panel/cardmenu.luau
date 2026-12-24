--!strict
-- What the ⋮ button of a card shows in place of its body. The shell's own menu opens only on a
-- right click, so it cannot serve a button.

local context = require("./context.luau")
local style = require("../ui/style.luau")

export type Item = { id: string, glyph: string, isEnabled: boolean, run: () -> () }

local WIDE = 480
local VERY_WIDE, MAX_ROW = 720, 48
local GAP = style.SPACE.sm

local M = {}

local function row(self: context.Panel, item: Item, width: number, height: number): UiNode
  local isDanger = item.id == "delete"
  local color = if isDanger then "error" else "on_surface"

  return ui.row({
    key = item.id,
    width = width,
    height = height,
    gap = style.SPACE.sm,
    paddingH = style.SPACE.md,
    align = "center",
    radius = style.radius(style.RADIUS.md),
    fill = if isDanger then "error/0.1" else "on_surface/0.05",
    opacity = if item.isEnabled then 1 else 0.4,
    onClick = function()
      if not item.isEnabled then
        return
      end

      self.menuFor = nil
      item.run()
      context.invalidate(self)
    end,
  }, {
    ui.glyph({ name = item.glyph, size = style.GLYPH.md, color = color }),
    ui.label({
      text = noctalia.tr(`menu.{item.id}`),
      fontSize = style.TYPE.caption,
      fontWeight = "medium",
      color = color,
      maxLines = 1,
      maxWidth = width - 2 * style.SPACE.md - 24,
    }),
  })
end

function M.draw(self: context.Panel, items: { Item }, width: number, height: number): UiNode
  local padding = self.look.padding
  local columns = if width >= VERY_WIDE then 4 elseif width >= WIDE then 3 else 2
  local rows = math.ceil(#items / columns)
  local cellWidth = (width - 2 * padding - (columns - 1) * GAP) / columns
  local cellHeight = math.min(MAX_ROW, (height - (rows - 1) * GAP) / rows)
  local lines = table.create(rows) :: { UiNode }

  for line = 1, rows do
    local cells: { UiNode } = {}

    for column = 1, columns do
      local item = items[(line - 1) * columns + column]

      if item then
        table.insert(cells, row(self, item, cellWidth, cellHeight))
      end
    end

    lines[line] = ui.row({ key = `line{line}`, gap = GAP }, cells)
  end

  return ui.column({
    key = "menu",
    width = width,
    height = height,
    paddingH = padding,
    gap = GAP,
    justify = "center",
  }, lines)
end

return table.freeze(M)
