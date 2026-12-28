--!strict
-- The designs of the bar widget: an icon with the charge of the emptiest side.

local label = require("../ui/label.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Design = "blocks" | "tubes" | "underline" | "number"
-- `level` is nil when nobody knows it, or when the settings hide it.
export type Look = { glyph: string, isOn: boolean, level: number?, isLow: boolean, hasNumber: boolean }

-- As the designs of the Monitor widget.
local ICON = 15
local BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT = 6, 40, 10
local TUBE_WIDTH, TUBE_HEIGHT = 6, 24
local UNDERLINE_WIDTH, UNDERLINE_HEIGHT, UNDERLINE_ICON = 26, 4, 16
local NUMBER_WIDTH = 34 -- of "100%", so that the bar does not move with the number
local FULL = 100

local M = {}

local function icon(look: Look, size: number): UiNode
  local color = if look.isOn then style.color("main") else "on_surface_variant"

  return ui.glyph({ key = "icon", name = look.glyph, size = size, color = color })
end

local function number(look: Look, level: number): UiNode
  return ui.row({ key = "number", minWidth = style.text(NUMBER_WIDTH), justify = "start", align = "center" }, {
    label.value(text.percent(level), { fontWeight = "medium", color = if look.isLow then "error" else nil }),
  })
end

function M.draw(design: Design, look: Look): UiNode
  local level = look.level

  if level == nil then
    return icon(look, ICON)
  end

  local share, color = level / FULL, if look.isLow then "error" else style.color("main")
  local children: { UiNode }

  if design == "underline" then
    children = {
      ui.column({ key = "underline", width = UNDERLINE_WIDTH, gap = style.SPACE.xs, align = "center" }, {
        icon(look, UNDERLINE_ICON),
        meter.bar(share, color, UNDERLINE_WIDTH, UNDERLINE_HEIGHT),
      }),
    }
  elseif design == "tubes" then
    children = { icon(look, ICON), meter.tube(share, color, TUBE_WIDTH, TUBE_HEIGHT) }
  elseif design == "number" then
    children = { icon(look, ICON) }
  else
    children = { icon(look, ICON), meter.level(share, color, BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT) }
  end

  if look.hasNumber or design == "number" then
    table.insert(children, number(look, level))
  end

  return ui.row({ key = design, gap = style.GAP.icon, align = "center" }, children)
end

-- A bar at the side has no width for the designs, so it has the number.
function M.drawVertical(look: Look): UiNode
  local children = { icon(look, ICON) }

  if look.level then
    table.insert(
      children,
      label.value(text.percent(look.level), {
        key = "number",
        fontSize = style.TYPE.mini,
        color = if look.isLow then "error" else nil,
      })
    )
  end

  return ui.column({ key = "vertical", gap = style.GAP.mark, align = "center" }, children)
end

return table.freeze(M)
