--!strict
-- The three modes of noise control and, for the headphones that have them, the kinds of cancelling and their strength.

local chips = require("../ui/chips.luau")
local headset = require("../lib/headset.luau")
local noise = require("../lib/noise.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local TILE, LARGE_TILE = 64, style.CONTROL.md

local M = {}

-- The names no longer fit side by side when the text is large.
local function boxes(): ((UiFlexProps?, { UiNode }?) -> UiNode, (UiFlexProps?, { UiNode }?) -> UiNode)
  if style.isTextLarge() then
    return ui.column, ui.row
  end

  return ui.row, ui.column
end

local function tile(mode: headset.Mode, isPicked: boolean, width: number, onClick: () -> ()): UiNode
  local _, box = boxes()

  return box({
    key = mode,
    width = width,
    height = style.text(if style.isTextLarge() then LARGE_TILE else TILE),
    gap = SPACE.xs,
    radius = style.radius(style.RADIUS.lg),
    fill = if isPicked then "primary" else "surface_container_highest",
    align = "center",
    justify = "center",
    onClick = onClick,
  }, {
    ui.glyph({ name = text.modeGlyph(mode), size = TYPE.header, color = if isPicked then "on_primary" else nil }),
    ui.label({
      text = text.mode(mode),
      fontSize = TYPE.mini,
      fontWeight = "medium",
      color = if isPicked then "on_primary" else "on_surface_variant",
      maxWidth = width - SPACE.sm,
      maxLines = 1,
    }),
  })
end

local function strength(view: views.View, current: headset.Noise, levels: number, width: number): UiNode
  local level = current.level or 0
  local function to(position: string): headset.Noise
    return { mode = "anc", scene = current.scene, level = tonumber(position) or 0 }
  end

  return ui.row({ key = "strength", width = width, gap = SPACE.md, align = "center" }, {
    ui.label({ text = noctalia.tr("noise.strength"), fontSize = TYPE.caption, color = "on_surface_variant" }),
    ui.slider({
      key = `slider:{current.scene}`,
      min = 0,
      max = levels - 1,
      step = 1,
      value = level,
      controlSize = "sm",
      flexGrow = 1,
      onChange = function(position)
        if tonumber(position) ~= level then
          view.drag("noise", to(position))
        end
      end,
      onDragEnd = view.drop,
    }),
    ui.label({ text = text.level(level), fontSize = TYPE.caption }),
  })
end

function M.draw(view: views.View): UiNode?
  local current: headset.Noise? = views.value(view, "noise")

  if current == nil then
    return nil
  end

  local room = view.width - 2 * SPACE.lg
  local box = boxes()
  local width = if style.isTextLarge() then room else (room - (#noise.MODES - 1) * SPACE.sm) / #noise.MODES
  local tiles: { UiNode } = {}

  for i, mode in noise.MODES do
    tiles[i] = tile(mode, mode == current.mode, width, function()
      if mode ~= current.mode then
        view.change("noise", { mode = mode })
      end
    end)
  end

  local children = { box({ key = "modes", gap = SPACE.sm }, tiles) }
  local scenes = noise.scenes(view.current.features)

  if current.mode == "anc" and #scenes > 0 then
    local options: { chips.Option } = {}

    for i, scene in scenes do
      options[i] = { value = scene, label = noctalia.tr(`scene.{scene}`) }
    end

    table.insert(
      children,
      chips.draw("scenes", options, current.scene, room, function(scene)
        local highest = math.max(1, view.current.features.scenes[scene] or 0) - 1
        view.change("noise", { mode = "anc", scene = scene, level = math.min(current.level or 0, highest) })
      end)
    )

    local levels = view.current.features.scenes[current.scene or ""] or 0

    if levels > 1 then
      table.insert(children, strength(view, current, levels, room))
    end
  end

  return style.card("noise", children)
end

return table.freeze(M)
