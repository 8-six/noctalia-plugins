--!strict
-- The block with the noise control, which is what the panel is about, and the card with the kinds of cancelling.

local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local mark = require("./mark.luau")
local noise = require("../lib/noise.luau")
local pills = require("./pills.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

local GAP = style.GAP
local MARK, MARK_GAP = 46, 12
local SCENE_HEIGHT, SCENE_GAP, SCENE_GLYPH = 58, 6, 18
local STRENGTH = 190 -- of the pills, beside their name
local PICKED, PICKED_LIT = 0.16, 0.24

local SCENE_GLYPHS = {
  adaptive = "wand",
  noise = "building-factory-2",
  travel = "plane",
  indoor = "sofa",
  wind = "wind",
}

local M = {}

local function levelsOf(view: views.View, scene: string): number
  return view.current.features.scenes[scene] or 0
end

local function detail(view: views.View, current: headset.Noise): string
  local scene, level = current.scene, current.level

  if current.mode ~= "anc" or scene == nil then
    return noctalia.tr(`noise.{current.mode}`)
  end

  local name = noctalia.tr(`scene.{scene}`)

  return if levelsOf(view, scene) > 1 and level then `{name} · {text.level(level)}` else name
end

-- nil for headphones whose noise control is not known.
function M.hero(view: views.View): UiNode?
  local current: headset.Noise? = view.current.state.noise

  if current == nil then
    return nil
  end

  local isOn = current.mode ~= "off"
  local block = if isOn then style.block("primary") else nil
  local ink = if block then block.ink else "on_surface"
  local room = style.inside(view.width)
  local words = room - MARK - MARK_GAP
  local modes: { pills.Pill } = {}

  for i, mode in noise.MODES do
    modes[i] = { value = mode, name = text.mode(mode), glyph = text.modeGlyph(mode) }
  end

  return ui.column({
    key = "noise",
    width = view.width,
    padding = GAP.card,
    gap = style.SPACE.lg,
    radius = style.radius(style.RADIUS.xl),
    fill = if block then block.fill else style.cardFill(),
    border = if block then block.border else style.border(),
    align = "stretch",
  }, {
    ui.row({ key = "now", gap = MARK_GAP, align = "center" }, {
      mark.draw(text.modeGlyph(current.mode), if block then block.mark else ink, MARK),
      ui.column({ key = "words", width = words, gap = GAP.mark, align = "start" }, {
        label.value(text.mode(current.mode), {
          key = "mode",
          fontSize = style.TYPE.header,
          fontWeight = "bold",
          color = ink,
          maxWidth = words,
        }),
        label.quiet(detail(view, current), {
          key = "detail",
          color = if block then `{ink}/0.8` else nil,
          maxWidth = words,
        }),
      }),
    }),
    pills.draw({
      key = "modes",
      pills = modes,
      picked = current.mode,
      width = room,
      ink = ink,
      paper = if block and not style.isQuiet() then block.fill else nil,
      onPick = function(mode)
        view.change("noise", { mode = mode })
      end,
    }),
  })
end

local function scene(view: views.View, name: string, isPicked: boolean, width: number): UiNode
  local color = if isPicked then "primary" else "on_surface_variant"

  local node = ui.column({
    key = name,
    width = width,
    height = style.text(SCENE_HEIGHT),
    gap = GAP.icon,
    radius = style.radius(style.RADIUS.lg),
    fill = if isPicked then `primary/{PICKED}` else "on_surface/0.05",
    align = "center",
    justify = "center",
    tooltip = noctalia.tr(`scene.{name}`),
    onClick = function()
      if not isPicked then
        view.change("noise", { mode = "anc", scene = name, level = levelsOf(view, name) // 2 })
      end
    end,
  }, {
    ui.glyph({ key = "glyph", name = SCENE_GLYPHS[name] or "ear-off", size = SCENE_GLYPH, color = color }),
    label.quiet(noctalia.tr(`scene.{name}`), {
      key = "name",
      fontSize = style.TYPE.mini,
      color = if isPicked then "on_surface" else nil,
      maxWidth = width - GAP.mark,
    }),
  })

  return lit.on(`scene:{name}`, node, { fill = if isPicked then `primary/{PICKED_LIT}` else "on_surface/0.1" })
end

-- nil unless the cancelling is on, in headphones that have several kinds of it.
function M.scenes(view: views.View): UiNode?
  local current: headset.Noise? = view.current.state.noise
  local names = noise.scenes(view.current.features)

  if current == nil or current.mode ~= "anc" or #names == 0 then
    return nil
  end

  local room = style.inside(view.width)
  local width = (room - (#names - 1) * SCENE_GAP) / #names
  local tiles: { UiNode } = {}

  for i, name in names do
    tiles[i] = scene(view, name, name == current.scene, width)
  end

  local children = { ui.row({ key = "scenes", gap = SCENE_GAP }, tiles) }
  local picked = current.scene
  local count = if picked then levelsOf(view, picked) else 0

  if picked and count > 1 then
    local levels: { pills.Pill } = {}

    for level = 0, count - 1 do
      levels[level + 1] = { value = tostring(level), name = text.level(level) }
    end

    table.insert(
      children,
      ui.row({ key = "strength", gap = GAP.block, align = "center" }, {
        label.value(noctalia.tr("noise.strength"), { key = "name", maxWidth = room - STRENGTH - 2 * GAP.block }),
        ui.spacer({ key = "room", flexGrow = 1 }),
        pills.draw({
          key = "levels",
          pills = levels,
          picked = tostring(current.level or 0),
          width = STRENGTH,
          ink = "on_surface",
          onPick = function(level)
            view.change("noise", { mode = "anc", scene = picked, level = tonumber(level) })
          end,
        }),
      })
    )
  end

  return style.card({ key = "cancelling" }, children)
end

return table.freeze(M)
