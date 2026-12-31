--!strict
-- The three modes of noise control and, for the headphones that have them, the kinds of cancelling and their strength.

local headset = require("../lib/headset.luau")
local label = require("../shared/label.luau")
local lit = require("../shared/lit.luau")
local noise = require("../lib/noise.luau")
local segments = require("../ui/segments.luau")
local strip = require("../ui/strip.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("../shared/title.luau")
local views = require("./view.luau")

local GAP = style.GAP
local BLOCK_WIDTH, BLOCK_HEIGHT, BLOCK_RADIUS = 44, 10, 2
local BLOCK_ROW = 28 -- taller than a block, so that it is easy to hit
local SCENE_GLYPHS =
  { adaptive = "wave-sine", noise = "volume", travel = "train", indoor = "home", wind = "wind" } :: { [string]: string }

local M = {}

local function modes(current: headset.Noise, view: views.View, width: number): UiNode
  local parts: { strip.Part } = {}

  for i, mode in noise.MODES do
    parts[i] = { value = mode, name = text.mode(mode), glyph = text.modeGlyph(mode) }
  end

  local function onPick(mode: string)
    view.change("noise", { mode = mode })
  end

  -- The names no longer fit side by side when the text is large.
  if style.isTextLarge() then
    local options: { segments.Option } = {}

    for i, part in parts do
      options[i] = { value = part.value, label = part.name, glyph = part.glyph }
    end

    return segments.draw({
      key = "modes",
      options = options,
      picked = current.mode,
      columns = 1,
      width = width,
      isMain = true,
      onPick = onPick,
    })
  end

  return strip.draw({
    key = "modes",
    parts = parts,
    picked = current.mode,
    width = width,
    isMain = true,
    onPick = onPick,
  })
end

local function kinds(current: headset.Noise, scenes: { string }, view: views.View, width: number): UiNode
  local parts: { strip.Part } = {}

  for i, scene in scenes do
    parts[i] = { value = scene, name = noctalia.tr(`scene.{scene}`), glyph = SCENE_GLYPHS[scene] }
  end

  return ui.column({ key = "kinds", gap = GAP.icon, align = "stretch" }, {
    ui.row({ key = "words", align = "center" }, {
      label.value(noctalia.tr("noise.scene"), { key = "name" }),
      ui.spacer({ key = "room", flexGrow = 1 }),
      label.quiet(if current.scene then noctalia.tr(`scene.{current.scene}`) else "", { key = "value" }),
    }),
    strip.draw({
      key = "scenes",
      parts = parts,
      picked = current.scene,
      width = width,
      onPick = function(scene)
        local highest = math.max(1, view.current.features.scenes[scene] or 0) - 1
        view.change("noise", { mode = "anc", scene = scene, level = math.min(current.level or 0, highest) })
      end,
    }),
  })
end

local function strength(current: headset.Noise, levels: number, view: views.View): UiNode
  local picked = current.level or 0
  local blocks: { UiNode } = {}

  for level = 0, levels - 1 do
    local fill = if level <= picked then style.color("main") else style.TRACK

    local block = ui.column({
      key = `level{level}`,
      height = BLOCK_ROW,
      justify = "center",
      radius = style.softened(BLOCK_RADIUS),
      tooltip = text.level(level),
      onClick = function()
        if level ~= picked then
          view.change("noise", { mode = "anc", scene = current.scene, level = level })
        end
      end,
    }, {
      ui.box({ width = BLOCK_WIDTH, height = BLOCK_HEIGHT, radius = style.softened(BLOCK_RADIUS), fill = fill }),
    })
    table.insert(blocks, lit.on(`level{level}`, block))
  end

  local children = {
    label.value(noctalia.tr("noise.strength"), { key = "name" }),
    ui.spacer({ key = "room", flexGrow = 1 }),
    ui.row({ key = "blocks", gap = GAP.mark }, blocks),
  }

  -- With large text there is no room for it, and the blocks say the same.
  if not style.isTextLarge() then
    table.insert(children, 3, label.quiet(text.level(picked), { key = "value" }))
  end

  return ui.row({ key = "strength", gap = GAP.block, align = "center" }, children)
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
      table.insert(children, strength(current, levels, view))
    end
  end

  return style.card({ key = "noise" }, children)
end

return table.freeze(M)
