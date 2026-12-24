--!strict
-- The page of the equalizer: a bar for each band and the presets.

local equalizer = require("../lib/equalizer.luau")
local header = require("./header.luau")
local headset = require("../lib/headset.luau")
local segments = require("../ui/segments.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local HEIGHT, TRACK, KNOB = 130, 6, 16
local SLIDER_HEIGHT, SLIDER_PADDING = style.CONTROL.sm, 2 -- the host's own
local RESTING = 0.45 -- the bars of a preset, whose gains the headphones do not say

local M = {}

local function label(key: string, content: string, isQuiet: boolean): UiNode
  return ui.label({
    key = key,
    text = content,
    fontSize = TYPE.mini,
    color = if isQuiet then "on_surface_variant" else nil,
    maxLines = 1,
  })
end

-- The host's sliders lie down, so this one is turned a quarter around its middle. The bar below it is what one sees.
local function grip(limit: number, gain: number, width: number, onChange: (number) -> (), onDrop: () -> ()): UiNode
  local length = HEIGHT - KNOB + 2 * (SLIDER_HEIGHT / 2 + SLIDER_PADDING)

  return ui.row({
    key = "grip",
    width = length,
    height = SLIDER_HEIGHT,
    opacity = 0,
    rotation = -90,
    align = "center",
    translateX = -(length + width) / 2 - TRACK / 2 - KNOB / 2,
    translateY = (HEIGHT - SLIDER_HEIGHT) / 2,
  }, {
    ui.slider({
      key = "slider",
      min = -limit,
      max = limit,
      step = 1,
      value = gain,
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(position)
        local wanted = tonumber(position)

        if wanted and wanted ~= gain then
          onChange(wanted)
        end
      end,
      onDragEnd = onDrop,
    }),
  })
end

local function bar(
  limit: number,
  gain: number,
  isKnown: boolean,
  width: number,
  onChange: (number) -> (),
  onDrop: () -> ()
): UiNode
  local reach = (HEIGHT - KNOB) / 2
  local middle = HEIGHT / 2
  local length = math.abs(gain) / limit * reach
  local opacity = if isKnown then 1 else RESTING
  local top = if gain > 0 then middle - length else middle
  -- Each layer goes back over the ones before it, since the host has nothing that stacks.
  local center = width / 2

  return ui.row({ key = "bar", width = width, height = HEIGHT, align = "start" }, {
    ui.box({
      key = "track",
      width = TRACK,
      height = HEIGHT,
      radius = style.round(TRACK),
      fill = "surface_container_highest",
      translateX = center - TRACK / 2,
    }),
    ui.box({
      key = "fill",
      opacity = opacity,
      width = TRACK,
      height = length,
      fill = "primary",
      translateX = center - 3 * TRACK / 2,
      translateY = top,
    }),
    ui.box({
      key = "knob",
      opacity = opacity,
      width = KNOB,
      height = KNOB,
      radius = style.round(KNOB),
      fill = "primary",
      translateX = center - 2 * TRACK - KNOB / 2,
      translateY = middle - gain / limit * reach - KNOB / 2,
    }),
    grip(limit, gain, width, onChange, onDrop),
  })
end

local function bands(view: views.View, curve: headset.Curve, room: number): UiNode
  local features = view.current.features
  local gains = equalizer.own(curve, features)
  local width = room / #features.equalizer.frequencies
  local columns: { UiNode } = {}

  for band, frequency in features.equalizer.frequencies do
    local gain = gains[band]

    columns[band] = ui.column({ key = `band{band}`, width = width, gap = SPACE.xs, align = "center" }, {
      label("gain", if curve.gains then equalizer.gain(gain) else " ", gain == 0),
      bar(features.equalizer.limit, gain, curve.gains ~= nil, width, function(wanted)
        view.drag("equalizer", equalizer.withGain(gains, band, wanted))
      end, view.drop),
      label("frequency", equalizer.frequency(frequency), true),
    })
  end

  return ui.row({ key = "bands", width = room }, columns)
end

function M.draw(view: views.View): { UiNode }
  local curve: headset.Curve = views.value(view, "equalizer") or { preset = "" }
  local room = view.width - 2 * SPACE.lg
  local options: { segments.Option } = {}

  for i, preset in view.current.features.equalizer.presets do
    options[i] = { value = preset, label = noctalia.tr(`preset.{preset}`) }
  end

  local reset = ui.button({
    key = "reset",
    text = noctalia.tr("action.flatten"),
    variant = "ghost",
    controlSize = "sm",
    onClick = function()
      view.change("equalizer", equalizer.flat(view.current.features))
    end,
  })
  local children = {
    bands(view, curve, room),
    -- Always there, so that the card below does not move under the pointer.
    ui.label({
      key = "hint",
      text = if curve.gains then text.preset(curve) else noctalia.tr("equalizer.hint"),
      fontSize = TYPE.mini,
      color = "on_surface_variant",
      maxWidth = room,
      maxLines = 1,
    }),
  }

  return {
    header.page(noctalia.tr("page.equalizer"), function()
      view.show("main")
    end, reset),
    style.card("bands", children),
    style.card("presets", {
      ui.label({ key = "title", text = noctalia.tr("equalizer.presets"), fontWeight = "semibold", maxLines = 1 }),
      segments.draw("options", options, curve.preset, if style.isTextLarge() then 2 else 3, room, function(preset)
        view.change("equalizer", { preset = preset })
      end),
    }),
  }
end

return table.freeze(M)
