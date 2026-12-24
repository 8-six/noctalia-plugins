--!strict
-- What the ⋮ button of a card shows in place of its body. The shell's own menu opens only on a
-- right click, so it cannot serve a button.

local context = require("./context.luau")
local kit = require("../ui/kit.luau")
local style = require("../ui/style.luau")

export type Item = { id: string, glyph: string, isEnabled: boolean, run: () -> () }

local WIDE = 480
local MIN_LABELED = 132 -- a narrower button shows only its icon
local VERY_WIDE, MAX_ROW = 720, 48
local GAP = style.SPACE.sm

local M = {}

local function button(self: context.Panel, item: Item, width: number, height: number): UiNode
  local label = noctalia.tr(`menu.{item.id}`)
  local isNarrow = width < style.text(MIN_LABELED)

  return ui.button({
    key = item.id,
    width = width,
    height = height,
    glyph = item.glyph,
    text = if isNarrow then "" else kit.besideGlyph(label, item.glyph),
    tooltip = if isNarrow then label else nil,
    contentAlign = if isNarrow then "center" else "start",
    variant = "default", -- also for Delete, which can be undone
    enabled = item.isEnabled,
    onClick = function()
      self.menuFor = nil
      item.run()
      context.invalidate(self)
    end,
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
        table.insert(cells, button(self, item, cellWidth, cellHeight))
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
