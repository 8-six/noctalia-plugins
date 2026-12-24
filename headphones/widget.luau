--!strict
-- [[widget]] The mode of noise control and the emptiest side, while headphones are here. A click opens the panel and a
-- middle click changes the mode.

local battery = require("./lib/battery.luau")
local client = require("./lib/client.luau")
local headset = require("./lib/headset.luau")
local keys = require("./lib/keys.luau")
local noise = require("./lib/noise.luau")
local text = require("./ui/text.luau")
local tokens = require("./lib/tokens.luau")

local LEVEL_WIDTH = 32 -- of "100%", so that the bar does not move with the number

local function tooltip(current: headset.Headset): string
  local control = current.state.noise
  local lines = { current.name, if control then text.mode(control.mode) else text.status(current) }
  local levels = text.batteries(current.state.battery)

  if levels ~= "" then
    table.insert(lines, levels)
  end

  return table.concat(lines, "\n")
end

local function draw()
  local current = headset.pick(client.snapshot().headsets)
  barWidget.setVisible(current ~= nil)

  if current == nil then
    return
  end

  local control = current.state.noise
  local children = {
    ui.glyph({
      key = "mode",
      name = if control then text.modeGlyph(control.mode) else text.glyph(current),
      color = if control and control.mode ~= "off" then "primary" else nil,
    }),
  }
  local lowest = battery.lowest(current.state.battery)

  if lowest and noctalia.getConfig("show_battery") ~= false then
    local limit = tonumber(noctalia.getConfig("low_battery")) or 0

    table.insert(
      children,
      ui.row({ key = "level", minWidth = LEVEL_WIDTH, justify = "center", align = "center" }, {
        ui.label({
          text = text.percent(lowest.level),
          color = if battery.isLow(lowest, limit) then "error" else nil,
        }),
      })
    )
  end

  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if barWidget.isVertical() then ui.column else ui.row
  barWidget.render(box({ gap = tokens.SPACE.xs, align = "center" }, children))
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

noctalia.state.watch(keys.SNAPSHOT, draw)
draw()
