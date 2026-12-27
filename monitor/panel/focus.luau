--!strict
-- The list first, under one tile for each resource.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")

local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local processes = require("./processes.luau")

local rate = require("./rate.luau")
local selections = require("./selection.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local tokens = require("../lib/tokens.luau")
local views = require("./view.luau")

type Tile = {
  key: string,
  title: string,
  detail: UiNode?,
  value: string,
  color: UiColor?,
  foot: (width: number) -> UiNode,
}

local WIDTH = 960 - 2 * tokens.PANEL_PADDING -- of the manifest
local FOOT = 34
local LIST_HEIGHT = 480
local PATH = 75 -- how wide it can be beside its title
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 12

local M = {}

-- With a large font there is no room beside the title.
local function detail(node: UiNode): UiNode?
  return if style.isTextLarge() then nil else node
end

local function share(key: string, value: number, beside: string, role: style.Role, points: { number }): Tile
  local color = meter.color(value, style.color(role))

  return {
    key = key,
    title = noctalia.tr(key),
    detail = detail(text.quiet(beside)),
    value = format.percent(value),
    color = if color == "error" then color else nil,
    foot = function(width)
      return chart.draw({ width = width, height = FOOT, points = points, color = style.color(role) })
    end,
  }
end

local function draw(tile: Tile, width: number): UiNode
  return style.card({ key = tile.key, width = width, gap = style.SPACE.sm }, {
    title.draw(tile.title, if tile.detail then { tile.detail } else {}),
    text.value(tile.value, { key = "value", fontSize = tokens.TYPE.header, fontWeight = "bold", color = tile.color }),
    tile.foot(layout.inside(width)),
  })
end

local function tiles(view: views.View): { Tile }
  local current, history = view.current, view.history
  local used = memory.share(current.memory.usedBytes, current.memory.totalBytes)
  local list = {
    share(
      "processor",
      current.processor.use,
      format.degrees(current.processor.celsius),
      "processor",
      histories.points(history.processor, 1)
    ),
    share("memory", used, format.bytes(current.memory.usedBytes), "memory", histories.points(history.memory, 1)),
  }

  if current.graphics then
    local points = histories.points(history.graphics, 1)
    local use = current.graphics.use or 0
    table.insert(list, share("graphics", use, format.degrees(current.graphics.celsius), "graphics", points))
  end

  if view.hasNetwork then
    table.insert(list, {
      key = "network",
      title = noctalia.tr("network"),
      detail = detail(rate.draw("sent", current.network.sent)),
      value = format.rate(current.network.received),
      foot = function(width)
        return chart.mirrored(width, FOOT - 1, history.received, history.sent, 0.6)
      end,
    })
  end

  if view.hasDisks then
    local fullest = current.disks.mounts[1]

    for _, mount in current.disks.mounts do
      if mount.usedBytes / mount.totalBytes > fullest.usedBytes / fullest.totalBytes then
        fullest = mount
      end
    end

    local use = memory.share(fullest.usedBytes, fullest.totalBytes)
    table.insert(list, {
      key = "disks",
      title = noctalia.tr("disks"),
      detail = text.quiet(fullest.path, { maxWidth = PATH }),
      value = format.percent(use),
      color = if meter.color(use, "") == "error" then "error" else nil,
      foot = function(width)
        return ui.row({ key = "level", height = FOOT, align = "end" }, {
          meter.level(width // BLOCK_PITCH, width, BLOCK_HEIGHT, {
            { share = use, color = meter.color(use, style.color("disks")) },
          }),
        })
      end,
    })
  end

  return list
end

function M.draw(selection: selections.Selection, view: views.View): UiNode
  selections.refresh(selection)
  local list = tiles(view)
  local width = (WIDTH - (#list - 1) * layout.GAP) / #list
  local nodes: { UiNode } = {}

  for i, tile in list do
    nodes[i] = draw(tile, width)
  end

  return ui.column({ key = "focus", width = WIDTH, gap = layout.GAP }, {
    ui.row({ key = "tiles", gap = layout.GAP }, nodes),
    processes.draw(selection, view, WIDTH, style.text(LIST_HEIGHT)),
  })
end

return table.freeze(M)
