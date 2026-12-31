--!strict
-- One of several on a common track. A part shows an icon, a name or both.

local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("./style.luau")

export type Part = { value: string, name: string, glyph: string? }

-- `isMain` is for the choice the card is about: the picked part has the main color. Without it the parts are only
-- icons, and their names are in the tooltips.
export type Strip = {
  key: string,
  parts: { Part },
  picked: string?,
  width: number,
  isMain: boolean?,
  onPick: (value: string) -> (),
}

local GAP = style.GAP
local PADDING = 3
local ICON_LETTERS = 5 -- the icon and the room around it, in letters
local HEIGHT, GLYPH, ICON = 32, 15, 17 -- ICON is of a part without a name

local M = {}

-- A long name takes more of the track than a short one.
local function share(part: Part): number
  return ICON_LETTERS + (utf8.len(part.name) or #part.name)
end

local function content(strip: Strip, part: Part): { UiNode }
  local isPicked = part.value == strip.picked
  local nodes: { UiNode } = {}

  if not strip.isMain then
    local color = if isPicked then style.color("main") else "on_surface_variant"

    return { ui.glyph({ key = "glyph", name = part.glyph or "", size = ICON, color = color }) }
  end

  local color = if isPicked then "on_primary" else "on_surface_variant"

  if part.glyph then
    table.insert(nodes, ui.glyph({ key = "glyph", name = part.glyph, size = GLYPH, color = color }))
  end

  table.insert(
    nodes,
    label.value(part.name, {
      key = "name",
      fontSize = style.TYPE.dense,
      fontWeight = if isPicked then "semibold" else "normal",
      color = color,
    })
  )

  return nodes
end

function M.draw(strip: Strip): UiNode
  local width = (strip.width - 2 * PADDING) / #strip.parts
  local fill = if strip.isMain then "primary" else "surface_container_highest"
  local nodes: { UiNode } = {}

  for i, part in strip.parts do
    local isPicked = part.value == strip.picked

    local node = ui.row({
      key = part.value,
      width = if strip.isMain then nil else width,
      flexGrow = if strip.isMain then share(part) else nil,
      height = style.text(HEIGHT),
      gap = GAP.icon,
      radius = style.radius(style.RADIUS.md),
      fill = if isPicked then fill else `{fill}/0`,
      border = if isPicked and not strip.isMain then "outline_variant" else nil,
      align = "center",
      justify = "center",
      tooltip = if strip.isMain then nil else part.name,
      onClick = function()
        if not isPicked then
          strip.onPick(part.value)
        end
      end,
    }, content(strip, part))
    nodes[i] = if isPicked then node else lit.on(`{strip.key}:{part.value}`, node)
  end

  return ui.row({
    key = strip.key,
    width = strip.width,
    padding = PADDING,
    radius = style.radius(style.RADIUS.md) + PADDING,
    fill = "surface_container_highest/0.55",
  }, nodes)
end

return table.freeze(M)
