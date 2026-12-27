--!strict
-- The icon of an app, or a window for one without.

local GLYPH_PART = 0.85 -- a glyph fills its box, and an image has a margin of its own

local M = {}

function M.draw(path: string?, size: number): UiNode
  if path then
    return ui.image({ key = "image", path = path, width = size, height = size, fit = "contain" })
  end

  return ui.row({ key = "glyph", width = size, height = size, align = "center", justify = "center" }, {
    ui.glyph({ name = "app-window", size = size * GLYPH_PART, color = "on_surface_variant" }),
  })
end

return table.freeze(M)
