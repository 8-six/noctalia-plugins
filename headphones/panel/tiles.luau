--!strict
-- The settings at hand and the way to the pages, two tiles in a row. A setting that is on lights up.

local label = require("../shared/label.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local views = require("./view.luau")

type Tile = {
  key: string,
  glyph: string,
  name: string,
  detail: string?,
  tooltip: string?,
  isOn: boolean,
  isPage: boolean,
  onClick: () -> (),
}

local SPACE, GAP = style.SPACE, style.GAP
local COLUMNS = 2
local HEIGHT, GLYPH, CHEVRON = 54, 18, 15
local ON_FILL, ON_BORDER = 0.16, 0.5 -- of the color

local M = {}

local function toggles(view: views.View): { Tile }
  local tiles: { Tile } = {}

  local function add(key: string, glyph: string)
    local value: boolean? = views.value(view, key)

    if value ~= nil then
      table.insert(tiles, {
        key = key,
        glyph = glyph,
        name = noctalia.tr(`setting.{key}`),
        detail = noctalia.tr(if value then "state.on" else "state.off"),
        tooltip = noctalia.tr(`detail.{key}`),
        isOn = value,
        isPage = false,
        onClick = function()
          view.change(key, not value)
        end,
      })
    end
  end

  add("ldac", "badge-hd")
  add("game", "device-gamepad-2")
  add("two_devices", "devices")

  return tiles
end

local function pages(view: views.View): { Tile }
  local tiles: { Tile } = {}
  local curve = view.current.state.equalizer

  local function add(page: views.Page, glyph: string, name: string, detail: string?)
    table.insert(tiles, {
      key = page,
      glyph = glyph,
      name = name,
      detail = detail,
      isOn = false,
      isPage = true,
      onClick = function()
        view.show(page)
      end,
    })
  end

  if curve then
    add("equalizer", "adjustments-horizontal", noctalia.tr("page.equalizer"), text.preset(curve))
  end

  if #view.current.features.keys > 0 then
    local kind = if text.isEarbuds(view.current) then "touches" else "buttons"
    add("keys", "hand-click", noctalia.tr(`page.{kind}`))
  end

  add("more", "settings", noctalia.tr("page.more"))

  return tiles
end

local function draw(tile: Tile, width: number): UiNode
  local color = style.color("main")
  local ending = if tile.isPage then CHEVRON + GAP.block else 0
  local room = width - 2 * SPACE.md - GLYPH - GAP.block - ending
  local words = { label.value(tile.name, { key = "name", fontWeight = "medium", maxWidth = room }) }

  if tile.detail then
    table.insert(words, label.quiet(tile.detail, { key = "detail", maxWidth = room }))
  end

  local children = {
    ui.glyph({
      key = "glyph",
      name = tile.glyph,
      size = GLYPH,
      color = if tile.isOn then color else "on_surface_variant",
    }),
    ui.column({ key = "words", flexGrow = 1, align = "start" }, words),
  }

  if tile.isPage then
    table.insert(
      children,
      ui.glyph({ key = "chevron", name = "chevron-right", size = CHEVRON, color = "on_surface_variant" })
    )
  end

  return style.tile({
    key = tile.key,
    width = width,
    height = style.text(HEIGHT),
    fill = if tile.isOn then `{color}/{ON_FILL}` else nil,
    border = if tile.isOn then `{color}/{ON_BORDER}` else nil,
    tooltip = tile.tooltip,
    onClick = tile.onClick,
  }, children)
end

function M.draw(view: views.View): UiNode
  local tiles = toggles(view)
  local others = pages(view)
  table.move(others, 1, #others, #tiles + 1, tiles)

  -- The names no longer fit side by side when the text is large.
  local columns = if style.isTextLarge() then 1 else COLUMNS
  local width = (view.width - (columns - 1) * GAP.block) / columns
  local rows: { UiNode } = {}

  for first = 1, #tiles, columns do
    local last = math.min(first + columns - 1, #tiles)
    local nodes: { UiNode } = {}

    for i = first, last do
      -- One that is alone in its row takes all of it.
      table.insert(nodes, draw(tiles[i], if first == last then view.width else width))
    end

    table.insert(rows, ui.row({ key = `row{first}`, gap = GAP.block }, nodes))
  end

  return ui.column({ key = "tiles", gap = GAP.block, align = "stretch" }, rows)
end

return table.freeze(M)
