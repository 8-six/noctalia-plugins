--!strict
-- The unsaved card, drawn beside its form.

local body = require("../ui/body.luau")
local context = require("./context.luau")
local style = require("../ui/style.luau")

type Panel = context.Panel

local PADDING, HEADER = 16, 44

local M = {}

function M.draw(self: Panel, title: string, width: number, height: number): UiNode
  local preview = self.preview
  local cardUi = context.cardUi(self, "preview")
  local headerRow = {
    ui.label({
      key = "title",
      text = title,
      fontSize = style.TYPE.body,
      fontWeight = "semibold",
      color = "on_surface",
      flexGrow = 1,
      maxLines = 1,
    }),
  }

  if preview and preview.isLoading then
    table.insert(headerRow, ui.glyph({ key = "busy", name = "loader-2", size = 14, color = "on_surface_variant" }))
  end

  return ui.column({
    key = "preview",
    width = width,
    height = HEADER + height + PADDING,
    align = "start",
    radius = context.radius(self, style.CORNER.xl),
    fill = "surface_container",
    border = "outline_variant/0.18",
    borderWidth = 1,
  }, {
    ui.row({ width = width, height = HEADER, paddingH = PADDING, gap = style.SPACE.sm, align = "center" }, headerRow),
    body.draw({
      state = if preview then preview.state else nil,
      width = width,
      height = height,
      padding = PADDING,
      focus = cardUi.focus,
      column = cardUi.column,
      tween = context.tween(self, "preview", 0),
      onColumn = function(column)
        if cardUi.column == column then
          return
        end

        cardUi.column = column
        context.invalidate(self)
      end,
      onFocus = function(index)
        cardUi.focus = index
        context.invalidate(self)
      end,
      actions = {},
    }),
  })
end

return table.freeze(M)
