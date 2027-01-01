--!strict
-- The designs of the bar widget: an icon with the charge of the emptiest side.

local label = require("../shared/label.luau")
local pulse = require("../shared/pulse.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

export type Design = "cell" | "number"
-- `level` is nil when nobody knows it, or when the settings hide it.
export type Look = { glyph: string, isOn: boolean, level: number?, isLow: boolean, blink: pulse.Pulse }

-- As the designs of the Monitor widget.
local ICON, MARK = 15, 12
local CELL_WIDTH, CELL_HEIGHT, CELL_RADIUS, CELL_LEAST = 34, 17, 5, 5
local POLE_WIDTH, POLE_HEIGHT = 2, 6
local CELL_TRACK = 0.3 -- of the color
local NUMBER_WIDTH = 34 -- of "100%", so that the bar does not move with the number
local FULL = 100

local M = {}

-- While a tool that the controls need is not there. The mark says that a click has something to do.
function M.absent(mark: string): UiNode
  return ui.row({ key = "absent", gap = 2, align = "center" }, {
    ui.glyph({ key = "icon", name = "headphones", size = ICON, color = "on_surface_variant" }),
    ui.glyph({ key = "mark", name = mark, size = MARK, color = "primary" }),
  })
end

local function icon(look: Look): UiNode
  local color = if look.isOn or look.blink.isBusy then "primary" else "on_surface_variant"

  return pulse.glyph(look.blink, look.glyph, ICON, color)
end

local function number(look: Look, level: number): UiNode
  return ui.row({ key = "number", minWidth = style.text(NUMBER_WIDTH), justify = "start", align = "center" }, {
    label.value(text.percent(level), { fontWeight = "medium", color = if look.isLow then "error" else nil }),
  })
end

-- The number inside a battery. It is drawn twice, and the copy on the filled part is cut where that part ends, so that it
-- can be read at any charge.
local function cell(look: Look, level: number): UiNode
  local color = if look.isLow then "error" else "primary"
  local width, height = style.text(CELL_WIDTH), style.text(CELL_HEIGHT)
  local filled = math.max(math.round(width * level / FULL), CELL_LEAST)
  local radius = style.softened(CELL_RADIUS)

  local function face(key: string, words: string): UiNode
    return ui.row({ key = key, width = width, height = height, align = "center", justify = "center" }, {
      label.value(tostring(level), {
        fontSize = style.TYPE.mini,
        fontWeight = "bold",
        color = words,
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
      }, { face("above", `on_{color}`) }),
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
    return icon(look)
  end

  local charge = if design == "number" then number(look, level) else cell(look, level)

  return ui.row({ key = design, gap = style.GAP.icon, align = "center" }, { icon(look), charge })
end

-- A bar at the side has no width for the designs, so it has the number.
function M.drawVertical(look: Look): UiNode
  local children = { icon(look) }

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
