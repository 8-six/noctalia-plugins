--!strict
-- The browsers as a grid to choose from.

local images = require("../lib/images.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

local COLUMNS, GAP = 4, 8
local HEIGHT, GLYPH = 70, 24

local M = {}

local function choice(image: images.Image, isChosen: boolean, width: number, onClick: () -> ()): UiNode
  local id = `image:{image.id}`
  local node = ui.column({
    key = image.id,
    width = width,
    height = style.text(HEIGHT),
    gap = style.GAP.icon,
    radius = style.radius(style.RADIUS.xl),
    fill = if isChosen then "primary/0.16" else style.cardFill(),
    border = if isChosen then "primary" elseif style.hasCardBorders() then "outline_variant" else nil,
    align = "center",
    justify = "center",
    onClick = onClick,
  }, {
    ui.glyph({
      key = "glyph",
      name = image.glyph,
      size = GLYPH,
      color = if isChosen then "primary" else "on_surface",
    }),
    label.quiet(image.name, {
      key = "name",
      color = if isChosen then "on_surface" else nil,
      fontWeight = if isChosen then "semibold" else nil,
      maxWidth = width - 2 * style.GAP.mark,
    }),
  })

  return lit.on(id, node, if isChosen then { fill = "primary/0.24" } else style.cardLit())
end

function M.grid(list: { images.Image }, chosen: string, width: number, onPick: (id: string) -> ()): UiNode
  local columns = math.min(COLUMNS, #list)
  local each = (width - (columns - 1) * GAP) / columns
  local lines: { UiNode } = {}

  for first = 1, #list, columns do
    local line: { UiNode } = {}

    for i = first, math.min(first + columns - 1, #list) do
      local image = list[i]
      table.insert(
        line,
        choice(image, image.id == chosen, each, function()
          onPick(image.id)
        end)
      )
    end

    table.insert(lines, ui.row({ key = `line{first}`, gap = GAP }, line))
  end

  return ui.column({ key = "browsers", gap = GAP, align = "start" }, lines)
end

return table.freeze(M)
