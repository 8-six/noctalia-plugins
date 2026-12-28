--!strict
-- The three modes of noise control and, for the headphones that have them, the kinds of cancelling and their strength.

local headset = require("../lib/headset.luau")
local label = require("../ui/label.luau")
local noise = require("../lib/noise.luau")
local segments = require("../ui/segments.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local views = require("./view.luau")

local LARGE_COLUMNS = 3
local STRENGTH = 90 -- room for its name
local SCENE_GLYPHS =
  { adaptive = "wave-sine", noise = "volume", travel = "train", indoor = "home", wind = "wind" } :: { [string]: string }

local M = {}

local function modes(current: headset.Noise, view: views.View, width: number): UiNode
  local options: { segments.Option } = {}

  for i, mode in noise.MODES do
    options[i] = { value = mode, label = text.mode(mode), glyph = text.modeGlyph(mode) }
  end

  return segments.draw({
    key = "modes",
    options = options,
    picked = current.mode,
    -- The names no longer fit side by side when the text is large.
    columns = if style.isTextLarge() then 1 else #options,
    width = width,
    isMain = true,
    onPick = function(mode)
      view.change("noise", { mode = mode })
    end,
  })
end

local function kinds(current: headset.Noise, scenes: { string }, view: views.View, width: number): UiNode
  local options: { segments.Option } = {}

  for i, scene in scenes do
    options[i] = { value = scene, label = noctalia.tr(`scene.{scene}`), glyph = SCENE_GLYPHS[scene] }
  end

  return segments.draw({
    key = "scenes",
    options = options,
    picked = current.scene,
    columns = if style.isTextLarge() then LARGE_COLUMNS else #options,
    width = width,
    onPick = function(scene)
      local highest = math.max(1, view.current.features.scenes[scene] or 0) - 1
      view.change("noise", { mode = "anc", scene = scene, level = math.min(current.level or 0, highest) })
    end,
  })
end

local function strength(current: headset.Noise, levels: number, view: views.View, width: number): UiNode
  local options: { segments.Option } = {}

  for i = 1, levels do
    options[i] = { value = tostring(i - 1), label = text.level(i - 1) }
  end

  local isStacked = style.isTextLarge()
  local box: (UiFlexProps?, { UiNode }?) -> UiNode = if isStacked then ui.column else ui.row
  local name = if isStacked then width else STRENGTH

  return box(
    { key = "strength", align = if isStacked then "start" else "center", gap = if isStacked then style.SPACE.xs else 0 },
    {
      ui.row({ key = "name", width = name, align = "center" }, { label.value(noctalia.tr("noise.strength")) }),
      segments.draw({
        key = "levels",
        options = options,
        picked = tostring(current.level or 0),
        columns = levels,
        width = if isStacked then width else width - name,
        onPick = function(level)
          view.change("noise", { mode = "anc", scene = current.scene, level = tonumber(level) or 0 })
        end,
      }),
    }
  )
end

function M.draw(view: views.View): UiNode?
  local current: headset.Noise? = views.value(view, "noise")

  if current == nil then
    return nil
  end

  local room = style.inside(view.width)
  local children = { title.draw(noctalia.tr("noise.title")), modes(current, view, room) }
  local scenes = noise.scenes(view.current.features)

  if current.mode == "anc" and #scenes > 0 then
    local levels = view.current.features.scenes[current.scene or ""] or 0
    table.insert(children, kinds(current, scenes, view, room))

    if levels > 1 then
      table.insert(children, strength(current, levels, view, room))
    end
  end

  return style.card({ key = "noise" }, children)
end

return table.freeze(M)
