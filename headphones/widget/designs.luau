--!strict
-- The designs of the bar widget: an icon with the charge of the emptiest side.

local label = require("../shared/label.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Design = "cell" | "blocks" | "tubes" | "underline" | "number"
-- `level` is nil when nobody knows it, or when the settings hide it.
export type Look = { glyph: string, isOn: boolean, level: number?, isLow: boolean, hasNumber: boolean }

-- As the designs of the Monitor widget.
local ICON, MARK = 15, 12
local BLOCKS, BLOCKS_WIDTH, BLOCK_HEIGHT = 6, 40, 10
local TUBE_WIDTH, TUBE_HEIGHT = 6, 24
local UNDERLINE_WIDTH, UNDERLINE_HEIGHT, UNDERLINE_ICON = 26, 4, 16
local CELL_WIDTH, CELL_HEIGHT, CELL_RADIUS, CELL_LEAST = 34, 17, 5, 5
local POLE_WIDTH, POLE_HEIGHT = 2, 6
local CELL_TRACK = 0.3 -- of the color
local NUMBER_WIDTH = 34 -- of "100%", so that the bar does not move with the number
local FULL = 100

-- What can be read on each color of the palettes.
local ON: { [string]: string? } = {
  primary = "on_primary",
  secondary = "on_secondary",
  tertiary = "on_tertiary",
  error = "on_error",
  on_surface = "surface",
}

local M = {}

-- While the program that controls the headphones is not there. The mark says that a click has something to do.
function M.absent(mark: string): UiNode
  return ui.row({ key = "absent", gap = 2, align = "center" }, {
    ui.glyph({ key = "icon", name = "headphones", size = ICON, color = "on_surface_variant" }),
    ui.glyph({ key = "mark", name = mark, size = MARK, color = style.color("main") }),
  })
end

local function icon(look: Look, size: number): UiNode
  local color = if look.isOn then style.color("main") else "on_surface_variant"

  return ui.glyph({ key = "icon", name = look.glyph, size = size, color = color })
end

local function number(look: Look, level: number): UiNode
  return ui.row({ key = "number", minWidth = style.text(NUMBER_WIDTH), justify = "start", align = "center" }, {
    label.value(text.percent(level), { fontWeight = "medium", color = if look.isLow then "error" else nil }),
  })
end

-- The number inside a battery. It is drawn twice, and the copy on the filled part is cut where that part ends, so that it
-- can be read at any charge.
local function cell(look: Look, level: number, color: string): UiNode
  local width, height = style.text(CELL_WIDTH), style.text(CELL_HEIGHT)
  local filled = math.max(math.round(width * level / FULL), CELL_LEAST)
  local radius = style.softened(CELL_RADIUS)

  local function face(key: string, words: string): UiNode
    return ui.row({ key = key, width = width, height = height, align = "center", justify = "center" }, {
      label.value(tostring(level), {
        fontSize = style.TYPE.mini,
        fontWeight = "bold",
        color = words,
        visible = look.hasNumber,
      }),
    })
  end

  return ui.row({ key = "cell", gap = 1, align = "center" }, {
    ui.row({
      key = "case",
      width = width,
      height = height,
      radius = radius,
      fill = `{color}/{CELL_TRACK}`,
      clip = true,
    }, {
      face("below", "on_surface"),
      ui.row({
        key = "filled",
        width = filled,
        height = height,
        radius = radius,
        fill = color,
        clip = true,
        translateX = -width,
      }, { face("above", ON[color] or "surface") }),
    }),
    ui.box({
      key = "pole",
      width = POLE_WIDTH,
      height = POLE_HEIGHT,
      radius = POLE_WIDTH / 2,
      fill = `{color}/{CELL_TRACK}`,
    }),
  })
end

function M.draw(design: Design, look: Look): UiNode
  local level = look.level

  if level == nil then
    return icon(look, ICON)
  end

  local share, color = level / FULL, if look.isLow then "error" else style.color("main")
  local children: { UiNode }

  if design == "cell" then
    children = { icon(look, ICON), cell(look, level, color) }
  elseif design == "underline" then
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

  if (look.hasNumber and design ~= "cell") or design == "number" then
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
