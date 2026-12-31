--!strict
-- The page of the equalizer: a fader for each band, filled from the middle, and the presets.

local equalizer = require("../lib/equalizer.luau")
local header = require("../shared/header.luau")
local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local TYPE = style.TYPE
local HEIGHT, TRACK, KNOB = 160, 6, 16
local GRIP_HEIGHT, GRIP_KNOB, GRIP_PADDING = style.CONTROL.sm, 14, 2 -- of the host's slider
local COLUMNS, CHIP_HEIGHT, CHIP_GAP = 3, 30, 6
local UNKNOWN = 0.4 -- the opacity of gains that the headphones do not say

local M = {}

-- The host's sliders lie down, so this one is turned a quarter around its middle. One does not see it, only the fader
-- that it moves.
local function grip(limit: number, gain: number, width: number, onChange: (number) -> (), onDrop: () -> ()): UiNode
  local length = HEIGHT + GRIP_KNOB - KNOB + 2 * GRIP_PADDING

  return ui.row({
    key = "grip",
    width = length,
    height = GRIP_HEIGHT,
    opacity = 0,
    rotation = -90,
    align = "center",
    translateX = (width - length) / 2 - 2 * TRACK - KNOB,
    translateY = (HEIGHT - GRIP_HEIGHT) / 2,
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

-- Nothing stacks in the host: each layer is moved back over the ones before it, whose widths are counted.
local function fader(limit: number, gain: number, width: number, onChange: (number) -> (), onDrop: () -> ()): UiNode
  local reach = (HEIGHT - KNOB) / 2
  local middle = HEIGHT / 2
  local y = middle - math.clamp(gain / limit, -1, 1) * reach
  local x = (width - TRACK) / 2

  return ui.row({ key = "fader", width = width, height = HEIGHT, align = "start" }, {
    ui.box({
      key = "track",
      width = TRACK,
      height = HEIGHT,
      radius = style.round(TRACK),
      fill = style.TRACK,
      translateX = x,
    }),
    ui.box({
      key = "fill",
      width = TRACK,
      height = math.max(1, math.abs(y - middle)),
      fill = if gain == 0 then "primary/0" else "primary",
      translateX = x - TRACK,
      translateY = math.min(y, middle),
    }),
    ui.box({
      key = "knob",
      width = KNOB,
      height = KNOB,
      radius = style.round(KNOB),
      fill = "primary",
      translateX = (width - KNOB) / 2 - 2 * TRACK,
      translateY = y - KNOB / 2,
    }),
    grip(limit, gain, width, onChange, onDrop),
  })
end

local function faders(view: views.View, curve: headset.Curve): UiNode
  local features = view.current.features
  local known = equalizer.gainsOf(curve, features)
  local gains = known or equalizer.flat(features).gains :: { number }
  local room = style.inside(view.width)
  local width = room / #gains
  local columns: { UiNode } = {}

  for i, gain in gains do
    columns[i] = ui.column({ key = `band{i}`, width = width, gap = style.GAP.icon, align = "center" }, {
      label.value(if known then equalizer.gain(gain) else "–", {
        key = "gain",
        fontSize = TYPE.mini,
        fontWeight = "medium",
        color = if known and gain ~= 0 then "primary" else "on_surface_variant",
      }),
      ui.column({ key = "body", opacity = if known then 1 else UNKNOWN }, {
        fader(features.equalizer.limit, gain, width, function(wanted)
          view.drag("equalizer", equalizer.withGain(gains, i, wanted))
        end, view.drop),
      }),
      label.quiet(equalizer.frequency(features.equalizer.frequencies[i]), { key = "frequency", fontSize = TYPE.mini }),
    })
  end

  local children = { ui.row({ key = "bands", width = room }, columns) }

  if known == nil then
    table.insert(
      children,
      label.quiet(noctalia.tr("equalizer.unknown"), { key = "unknown", maxWidth = room, maxLines = 3 })
    )
  end

  return style.card({ key = "faders" }, children)
end

local function chip(view: views.View, preset: string, isPicked: boolean, width: number): UiNode
  local node = ui.row({
    key = preset,
    width = width,
    height = style.text(CHIP_HEIGHT),
    radius = style.radius(style.RADIUS.lg),
    fill = if isPicked then "primary" else "on_surface/0.06",
    align = "center",
    justify = "center",
    onClick = function()
      if not isPicked then
        view.change("equalizer", { preset = preset })
      end
    end,
  }, {
    label.value(text.preset({ preset = preset }), {
      key = "name",
      fontSize = TYPE.dense,
      fontWeight = if isPicked then "semibold" else nil,
      color = if isPicked then "on_primary" else nil,
      maxWidth = width - style.SPACE.sm,
    }),
  })

  return if isPicked then node else lit.on(`preset:{preset}`, node, { fill = "on_surface/0.12" })
end

local function presets(view: views.View, curve: headset.Curve): UiNode
  local names = view.current.features.equalizer.presets
  local width = (style.inside(view.width) - (COLUMNS - 1) * CHIP_GAP) / COLUMNS
  local isOwn = table.find(names, curve.preset) == nil
  local rows: { UiNode } = {}

  for first = 1, #names, COLUMNS do
    local chips: { UiNode } = {}

    for i = first, math.min(first + COLUMNS - 1, #names) do
      table.insert(chips, chip(view, names[i], names[i] == curve.preset, width))
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = CHIP_GAP }, chips))
  end

  return style.card({ key = "presets" }, {
    title.draw(noctalia.tr("equalizer.presets"), {
      label.quiet(if isOwn then text.preset(curve) else "", { key = "own", color = "primary", visible = isOwn }),
    }),
    ui.column({ key = "rows", gap = CHIP_GAP }, rows),
  })
end

function M.draw(view: views.View): { UiNode }
  local curve: headset.Curve = views.value(view, "equalizer") or { preset = "" }

  return {
    header.page(noctalia.tr("page.equalizer"), function()
      view.show("main")
    end, {
      header.button("reset", "restore", noctalia.tr("equalizer.flatten"), function()
        view.change("equalizer", equalizer.flat(view.current.features))
      end),
    }),
    faders(view, curve),
    presets(view, curve),
  }
end

return table.freeze(M)
