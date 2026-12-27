--!strict
-- A resource in a small card: its number, and its history below.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local rate = require("./rate.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local tokens = require("../lib/tokens.luau")
local views = require("./view.luau")

type Tile = {
  detail: UiNode?,
  value: string,
  color: UiColor?,
  foot: (width: number, height: number) -> UiNode,
}

local VALUE, FOOT = 26, 34
local DETAIL_LEAST = 130 -- width with room for more than the title
local PATH = 75 -- how wide it can be beside its title
local BLOCK_PITCH, BLOCK_HEIGHT = 9, 12

local M = {}

local function share(value: number, beside: string, role: style.Role, points: { number }): Tile
  local color = meter.color(value, style.color(role))

  return {
    detail = text.quiet(beside),
    value = format.percent(value),
    color = if color == "error" then color else nil,
    foot = function(width: number, height: number)
      return chart.draw({ width = width, height = height, points = points, color = style.color(role) })
    end,
  }
end

local TILES: { [string]: ((view: views.View) -> Tile)? } = {
  processor = function(view)
    local processor = view.current.processor
    local points = histories.points(view.history.processor, 1)

    return share(processor.use, format.degrees(processor.celsius), "processor", points)
  end,
  memory = function(view)
    local current = view.current.memory
    local used = memory.share(current.usedBytes, current.totalBytes)

    return share(used, format.bytes(current.usedBytes), "memory", histories.points(view.history.memory, 1))
  end,
  graphics = function(view)
    local graphics = view.current.graphics
    local use = if graphics then graphics.use or 0 else 0
    local celsius = if graphics then graphics.celsius else nil

    return share(use, format.degrees(celsius), "graphics", histories.points(view.history.graphics, 1))
  end,
  network = function(view)
    local network, history = view.current.network, view.history

    return {
      detail = rate.draw("sent", network.sent),
      value = format.rate(network.received),
      foot = function(width: number, height: number)
        return chart.mirrored(width, height - 1, history.received, history.sent, 0.6)
      end,
    }
  end,
  disks = function(view)
    local mounts = view.current.disks.mounts
    local fullest = mounts[1]

    for _, mount in mounts do
      if mount.usedBytes / mount.totalBytes > fullest.usedBytes / fullest.totalBytes then
        fullest = mount
      end
    end

    local use = memory.share(fullest.usedBytes, fullest.totalBytes)

    return {
      detail = text.quiet(fullest.path, { maxWidth = PATH }),
      value = format.percent(use),
      color = if meter.color(use, "") == "error" then "error" else nil,
      foot = function(width: number, height: number)
        return ui.row({ key = "level", height = height, align = "end" }, {
          meter.level(width // BLOCK_PITCH, width, BLOCK_HEIGHT, {
            { share = use, color = meter.color(use, style.color("disks")) },
          }),
        })
      end,
    }
  end,
}

local function chrome(): number
  return 2 * style.GAP.card + title.height() + style.text(VALUE) + 2 * style.SPACE.sm
end

function M.height(): number
  return chrome() + FOOT
end

function M.has(id: string): boolean
  return TILES[id] ~= nil
end

function M.draw(id: string, view: views.View, width: number, height: number): UiNode
  local describe = assert(TILES[id], "a card without a tile")
  local tile = describe(view)
  local inner = layout.inside(width)
  -- With a large font there is no room beside the title.
  local hasDetail = tile.detail ~= nil and inner >= DETAIL_LEAST and not style.isTextLarge()

  return style.card({ key = id, width = width, height = height, gap = style.SPACE.sm }, {
    title.draw(noctalia.tr(id), if hasDetail then { tile.detail :: UiNode } else {}, if hasDetail then nil else inner),
    ui.row({ key = "value", height = style.text(VALUE), align = "center" }, {
      text.value(tile.value, { fontSize = tokens.TYPE.header, fontWeight = "bold", color = tile.color }),
    }),
    tile.foot(inner, height - chrome()),
  })
end

return table.freeze(M)
