--!strict
-- [[widget]] The mode of noise control and the emptiest side, while headphones are here or a tool is missing. A click opens the panel and a middle click changes the mode.

local battery = require("./lib/battery.luau")
local client = require("./lib/client.luau")
local designs = require("./widget/designs.luau")
local headset = require("./lib/headset.luau")
local keys = require("./lib/keys.luau")
local noise = require("./lib/noise.luau")
local style = require("./ui/style.luau")
local text = require("./ui/text.luau")

-- Without the tools nobody knows whether headphones are here, so the widget stays and leads to the panel.
local MARKS: { [client.Program]: string? } = { missing = "alert-triangle" }

local function tooltip(current: headset.Headset): { TooltipRow }
  local control = current.state.noise
  local rows: { TooltipRow } =
    { { key = current.name, value = if control then text.mode(control.mode) else text.status(current) } }

  for _, side in battery.SIDES do
    local charge = current.state.battery[side]

    if charge then
      table.insert(rows, { key = noctalia.tr(`battery.{side}`), value = text.percent(charge.level) })
    end
  end

  return rows
end

local function lookOf(current: headset.Headset): designs.Look
  local control = current.state.noise
  local lowest = if noctalia.getConfig("show_battery") ~= false then battery.lowest(current.state.battery) else nil
  local limit = tonumber(noctalia.getConfig("low_battery")) or 0

  return {
    glyph = if control then text.modeGlyph(control.mode) else text.glyph(current),
    isOn = control ~= nil and control.mode ~= "off",
    level = if lowest then lowest.level else nil,
    isLow = lowest ~= nil and battery.isLow(lowest, limit),
    hasNumber = noctalia.getConfig("show_number") ~= false,
  }
end

local function drawAbsent(program: client.Program)
  local mark = MARKS[program]
  barWidget.setVisible(mark ~= nil)

  if mark == nil then
    return
  end

  barWidget.render(designs.absent(mark))
  barWidget.setTooltip(noctalia.tr(`outside.{program}.title`))
end

local function draw()
  local snapshot = client.snapshot()
  local current = headset.pick(snapshot.headsets)

  if current == nil then
    drawAbsent(snapshot.program)
    return
  end

  barWidget.setVisible(true)

  local look = lookOf(current)
  local design = noctalia.getConfig("design") :: designs.Design -- a select of the manifest
  barWidget.render(if barWidget.isVertical() then designs.drawVertical(look) else designs.draw(design, look))
  barWidget.setTooltip(tooltip(current))
end

function onClick()
  client.openPanel()
end

function onMiddleClick()
  local current = headset.pick(client.snapshot().headsets)

  if current and current.state.noise then
    client.set(current.address, "noise", { mode = noise.next(current.state.noise.mode) })
  end
end

style.follow()
noctalia.state.watch(keys.SNAPSHOT, draw)
draw()
