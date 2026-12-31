--!strict
-- The blocks of the panel: a large one that says what goes on, and smaller ones to click.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

export type Tile = {
  key: string,
  glyph: string,
  title: string,
  detail: string,
  isMarked: boolean?, -- just copied
  onClick: () -> (),
}

local PADDING, HEIGHT = 12, 102
local MARK, GLYPH = 28, 16
local BUTTON, BUTTON_GLYPH = 36, 16

local M = { PADDING = PADDING }

local function mark(glyph: string, color: string, size: number, glyphSize: number): UiNode
  return ui.column({
    key = "mark",
    width = size,
    height = size,
    radius = style.round(size),
    fill = `{color}/0.14`,
    align = "center",
    justify = "center",
  }, { ui.glyph({ name = glyph, size = glyphSize, color = color }) })
end

function M.mark(glyph: string, color: string): UiNode
  return mark(glyph, color, 44, 24)
end

function M.small(tile: Tile, width: number): UiNode
  local room = width - 2 * PADDING
  local color = if tile.isMarked then style.ON else "primary"
  local node = ui.column({
    key = tile.key,
    width = width,
    height = style.text(HEIGHT),
    padding = PADDING,
    radius = style.radius(style.RADIUS.xl),
    fill = style.cardFill(),
    border = if style.hasCardBorders() then "outline_variant" else nil,
    justify = "space_between",
    align = "start",
    onClick = tile.onClick,
  }, {
    mark(if tile.isMarked then "check" else tile.glyph, color, MARK, GLYPH),
    ui.column({ key = "words", width = room, gap = style.GAP.mark, align = "start" }, {
      label.value(tile.title, { key = "title", fontWeight = "semibold", maxWidth = room }),
      label.quiet(tile.detail, { key = "detail", maxWidth = room }),
    }),
  })

  return lit.on(tile.key, node, style.cardLit())
end

-- A button on a filled block, which the host's own would not stand out from. `isStrong` has the colors the other way.
function M.button(
  key: string,
  glyph: string,
  words: string,
  width: number,
  isStrong: boolean,
  onClick: () -> ()
): UiNode
  local node = ui.row({
    key = key,
    width = width,
    height = style.text(BUTTON),
    gap = style.GAP.icon,
    radius = style.round(BUTTON),
    fill = if isStrong then "on_primary" else "on_primary/0.14",
    align = "center",
    justify = "center",
    onClick = onClick,
  }, {
    ui.glyph({ key = "glyph", name = glyph, size = BUTTON_GLYPH, color = if isStrong then "primary" else "on_primary" }),
    label.value(words, {
      key = "words",
      fontWeight = "semibold",
      color = if isStrong then "primary" else "on_primary",
      maxWidth = width - BUTTON_GLYPH - 4 * style.GAP.icon,
    }),
  })

  return lit.on(key, node, { fill = if isStrong then "on_primary/0.85" else "on_primary/0.24" })
end

return table.freeze(M)
