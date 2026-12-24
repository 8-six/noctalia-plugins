--!strict
-- The three modes of noise control and, for the headphones that have them, the kinds of cancelling and their strength.

local headset = require("../lib/headset.luau")
local noise = require("../lib/noise.luau")
local segments = require("../ui/segments.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local SPACE, TYPE = style.SPACE, style.TYPE
local TILE, LARGE_TILE = 64, style.CONTROL.md

local LARGE_COLUMNS = 3
local SCENE_GLYPHS =
  { adaptive = "wave-sine", noise = "volume", travel = "train", indoor = "home", wind = "wind" } :: { [string]: string }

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

local function strength(current: headset.Noise, levels: number, width: number, onPick: (number) -> ()): UiNode
  local options: { segments.Option } = {}

  for i = 1, levels do
    options[i] = { value = tostring(i - 1), label = text.level(i - 1) }
  end

  return ui.column({ key = "strength", gap = SPACE.xs, align = "start" }, {
    ui.label({
      key = "title",
      text = noctalia.tr("noise.strength"),
      fontSize = TYPE.caption,
      color = "on_surface_variant",
    }),
    segments.draw("levels", options, tostring(current.level or 0), levels, width, function(level)
      onPick(tonumber(level) or 0)
    end),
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
    local levels = view.current.features.scenes[current.scene or ""] or 0
    local options: { segments.Option } = {}

    for i, scene in scenes do
      options[i] = { value = scene, label = noctalia.tr(`scene.{scene}`), glyph = SCENE_GLYPHS[scene] }
    end

    -- Five names only fit side by side at the normal text size.
    local columns = if style.isTextLarge() then LARGE_COLUMNS else #options
    table.insert(
      children,
      segments.draw("scenes", options, current.scene, columns, room, function(scene)
        local highest = math.max(1, view.current.features.scenes[scene] or 0) - 1
        view.change("noise", { mode = "anc", scene = scene, level = math.min(current.level or 0, highest) })
      end)
    )

    if levels > 1 then
      table.insert(
        children,
        strength(current, levels, room, function(level)
          view.change("noise", { mode = "anc", scene = current.scene, level = level })
        end)
      )
    end
  end

  return style.card("noise", children)
end

return table.freeze(M)
