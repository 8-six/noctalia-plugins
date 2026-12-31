--!strict
-- The page of the equalizer: the presets, and a curve with a knob for each band.

local equalizer = require("../lib/equalizer.luau")
local header = require("../shared/header.luau")
local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local picker = require("./picker.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local HEIGHT, KNOB, KNOB_BORDER, LINE = 180, 12, 2, 2
local REACH = 0.86 -- of the height, for the limits, so that a knob at one stays inside
local GRAPH_ROOM = 0.88 -- of its height, that the host's graph draws in
local GRID_STEPS = 4
local AREA = 0.18
local SLIDER_HEIGHT, SLIDER_PADDING = style.CONTROL.sm, 2 -- the host's own
local SLIDER_KNOB = 14
local RESTING = 0.45 -- the curve of a preset, whose gains the headphones do not say

local M = {}

-- Where a gain is, from the top.
local function at(gain: number, limit: number): number
  return HEIGHT / 2 * (1 - gain / limit * REACH)
end

-- The host's sliders lie down, so this one is turned a quarter around its middle. One does not see it, only the knob on
-- the curve that it moves. `offset` puts its middle over the band.
local function grip(
  key: string,
  limit: number,
  gain: number,
  length: number,
  offset: number,
  onChange: (number) -> (),
  onDrop: () -> ()
): UiNode
  return ui.row({
    key = key,
    width = length,
    height = SLIDER_HEIGHT,
    opacity = 0,
    rotation = -90,
    align = "center",
    translateX = offset,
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

-- The host has nothing that stacks: each layer is moved back over the ones before it, and what they took is counted.
local function chart(view: views.View, curve: headset.Curve, room: number): UiNode
  local features = view.current.features
  local limit = features.equalizer.limit
  local gains = equalizer.own(curve, features)
  local band = room / #gains
  local opacity = if curve.gains then 1 else RESTING
  local layers: { UiNode } = {}
  local taken = 0

  local function add(width: number, make: (offset: number) -> UiNode)
    table.insert(layers, make(-taken))
    taken += width
  end

  for step = 0, GRID_STEPS do
    add(room, function(offset)
      return ui.box({
        key = `grid{step}`,
        width = room,
        height = 1,
        fill = if step == GRID_STEPS / 2 then "outline_variant" else "outline_variant/0.35",
        translateX = offset,
        translateY = math.round((HEIGHT - 1) * step / GRID_STEPS),
      })
    end)
  end

  add(room - band, function(offset)
    return ui.graph({
      key = "line",
      width = room - band,
      height = HEIGHT,
      values = equalizer.line(gains, limit, REACH / GRAPH_ROOM),
      color = style.color("main"),
      lineWidth = LINE,
      fillOpacity = AREA,
      opacity = opacity,
      translateX = offset + band / 2,
    })
  end)

  for i, gain in gains do
    add(KNOB, function(offset)
      return ui.box({
        key = `knob{i}`,
        width = KNOB,
        height = KNOB,
        radius = style.round(KNOB),
        fill = "surface_container",
        border = style.color("main"),
        borderWidth = KNOB_BORDER,
        opacity = opacity,
        translateX = offset + (i - 0.5) * band - KNOB / 2,
        translateY = at(gain, limit) - KNOB / 2,
      })
    end)
  end

  local length = HEIGHT * REACH + SLIDER_KNOB + 2 * SLIDER_PADDING

  for i, gain in gains do
    add(length, function(offset)
      return grip(`grip{i}`, limit, gain, length, offset + (i - 0.5) * band - length / 2, function(wanted)
        view.drag("equalizer", equalizer.withGain(gains, i, wanted))
      end, view.drop)
    end)
  end

  return ui.row({ key = "chart", width = room, height = HEIGHT, align = "start" }, layers)
end

-- The frequency of each band, with its gain when the headphones say it.
local function legend(view: views.View, curve: headset.Curve, room: number): UiNode
  local features = view.current.features
  local columns: { UiNode } = {}

  for i, frequency in features.equalizer.frequencies do
    local gain = if curve.gains then curve.gains[i] else nil

    columns[i] = ui.column({
      key = `band{i}`,
      width = room / #features.equalizer.frequencies,
      gap = style.GAP.mark,
      align = "center",
    }, {
      label.quiet(equalizer.frequency(frequency), { key = "frequency", fontSize = TYPE.mini }),
      label.value(if gain then equalizer.gain(gain) else " ", {
        key = "gain",
        fontSize = TYPE.mini,
        color = if gain == 0 then "on_surface_variant" else nil,
      }),
    })
  end

  return ui.row({ key = "legend", width = room }, columns)
end

-- A curve that is not one of the presets, such as the user's own, is in the list only while it is on.
local function presets(view: views.View, curve: headset.Curve, room: number): UiNode
  local values = table.clone(view.current.features.equalizer.presets)
  local labels: { string } = {}

  if not table.find(values, curve.preset) then
    table.insert(values, 1, curve.preset)
  end

  for i, preset in values do
    labels[i] = text.preset({ preset = preset })
  end

  return picker.draw(
    "presets",
    noctalia.tr("equalizer.preset"),
    nil,
    labels,
    table.find(values, curve.preset),
    room,
    function(picked)
      view.change("equalizer", { preset = values[picked] })
    end
  )
end

function M.draw(view: views.View): { UiNode }
  local curve: headset.Curve = views.value(view, "equalizer") or { preset = "" }
  local room = style.inside(view.width)

  local reset = ui.button({
    key = "reset",
    text = noctalia.tr("action.flatten"),
    fontSize = TYPE.caption,
    variant = "ghost",
    controlSize = "sm",
    onClick = function()
      view.change("equalizer", equalizer.flat(view.current.features))
    end,
  })

  return {
    header.page(noctalia.tr("page.equalizer"), function()
      view.show("main")
    end, { reset }),
    style.card({ key = "equalizer", gap = style.GAP.card }, {
      presets(view, curve, room),
      ui.column({ key = "curve", gap = SPACE.xs }, { chart(view, curve, room), legend(view, curve, room) }),
    }),
  }
end

return table.freeze(M)
