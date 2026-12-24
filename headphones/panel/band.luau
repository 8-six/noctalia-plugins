--!strict
-- The band with the charge of each side.

local battery = require("../lib/battery.luau")
local headset = require("../lib/headset.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local TRACK = SPACE.xs
local FULL = 100

local M = {}

local function cell(side: string, current: headset.Battery, width: number, limit: number): UiNode
  local color = if battery.isLow(current, limit) then "error" else "primary"
  local name = {
    ui.label({
      key = "name",
      text = noctalia.tr(`battery.{side}`),
      fontSize = TYPE.caption,
      color = "on_surface_variant",
      maxLines = 1,
    }),
    ui.box({ key = "room", flexGrow = 1 }),
  }
  local level = ui.label({
    key = "level",
    text = text.percent(current.level),
    fontSize = TYPE.title,
    fontWeight = "semibold",
    color = if color == "error" then color else nil,
  })

  if current.charging then
    table.insert(name, 2, ui.glyph({ key = "charging", name = "bolt", size = TYPE.caption, color = "primary" }))
  end

  local children = {
    ui.row({ key = "words", gap = SPACE.xs, align = "center" }, name),
    ui.progress({
      key = "bar",
      progress = current.level / FULL,
      height = TRACK,
      radius = style.round(TRACK),
      fill = color,
      track = `{color}/0.2`,
    }),
  }

  if style.isTextLarge() then
    table.insert(children, 2, level)
  else
    table.insert(name, level)
  end

  return ui.column({ key = side, width = width, gap = SPACE.xs, align = "stretch" }, children)
end

-- nil while no side is known.
function M.draw(batteries: { [string]: headset.Battery? }, width: number): UiNode?
  local limit = tonumber(noctalia.getConfig("low_battery")) or 0
  local sides: { string } = {}

  for _, side in battery.SIDES do
    if batteries[side] then
      table.insert(sides, side)
    end
  end

  if #sides == 0 then
    return nil
  end

  local room = (width - 2 * SPACE.lg - (#sides - 1) * SPACE.lg) / #sides
  local cells: { UiNode } = {}

  for i, side in sides do
    cells[i] = cell(side, batteries[side] :: headset.Battery, room, limit)
  end

  return ui.row({
    key = "band",
    gap = SPACE.lg,
    padding = SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = "primary/0.14",
  }, cells)
end

return table.freeze(M)
