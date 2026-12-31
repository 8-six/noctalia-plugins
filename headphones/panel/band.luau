--!strict
-- The card with the charge of each side.

local battery = require("../lib/battery.luau")
local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local meter = require("../ui/meter.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")

local GAP = style.GAP
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 10
local CHARGING = 14
local FULL = 100

local M = {}

local function cell(side: string, current: headset.Battery, width: number, limit: number): UiNode
  local color = if battery.isLow(current, limit) then "error" else style.color(side)
  local words = {
    label.value(noctalia.tr(`battery.{side}`), { key = "name", fontWeight = "medium" }),
    ui.spacer({ key = "room", flexGrow = 1 }),
    label.value(text.percent(current.level), {
      key = "level",
      fontWeight = "semibold",
      color = if color == "error" then color else nil,
    }),
  }

  if current.charging then
    table.insert(words, 2, ui.glyph({ key = "charging", name = "bolt", size = CHARGING, color = color }))
  end

  return ui.column({ key = side, width = width, gap = GAP.icon, align = "stretch" }, {
    ui.row({ key = "words", gap = GAP.icon, align = "center" }, words),
    meter.level(current.level / FULL, color, width // BLOCK_PITCH, width, BLOCK_HEIGHT),
  })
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

  -- The numbers no longer fit side by side when the text is large.
  local isStacked = style.isTextLarge()
  local inside, gap = style.inside(width), style.SPACE.lg
  local room = if isStacked then inside else (inside - (#sides - 1) * gap) / #sides
  local cells: { UiNode } = {}

  for i, side in sides do
    cells[i] = cell(side, batteries[side] :: headset.Battery, room, limit)
  end

  return style.card({ key = "band" }, {
    if isStacked
      then ui.column({ key = "sides", gap = style.SPACE.md }, cells)
      else ui.row({ key = "sides", gap = gap }, cells),
  })
end

return table.freeze(M)
