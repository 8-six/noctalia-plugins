--!strict
-- The browsers as a grid to choose from.

local images = require("../lib/images.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")

local COLUMNS, GAP = 4, 8
local HEIGHT, GLYPH = 70, 24

local M = { COLUMNS = COLUMNS }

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

-- The first `count` of them.
function M.grid(chosen: string, count: number, width: number, onPick: (id: string) -> ()): UiNode
  local each = (width - (COLUMNS - 1) * GAP) / COLUMNS
  local lines: { UiNode } = {}

  for first = 1, count, COLUMNS do
    local line: { UiNode } = {}

    for i = first, math.min(first + COLUMNS - 1, count) do
      local image = images.ALL[i]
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
