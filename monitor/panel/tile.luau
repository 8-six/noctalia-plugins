--!strict
-- A resource in a small card: its number, and its history below.

local cards = require("./cards.luau")
local chart = require("../ui/chart.luau")
local disktile = require("./disktile.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local label = require("../shared/label.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local rate = require("./rate.luau")
local style = require("../ui/style.luau")
local title = require("./title.luau")
local tokens = require("../shared/tokens.luau")
local views = require("./view.luau")

local VALUE, FOOT = 26, 34
local DETAIL_LEAST = 130 -- width with room for more than the title

local M = {}

local function share(value: number, beside: string, role: style.Role, points: { number }): cards.Tile
  local color = meter.color(value, style.color(role))

  return {
    detail = label.quiet(beside),
    value = format.percent(value),
    color = if color == "error" then color else nil,
    foot = function(width: number, height: number)
      return chart.draw({ width = width, height = height, points = points, color = style.color(role) })
    end,
  }
end

local TILES: { [string]: ((view: views.View) -> cards.Tile)? } = {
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
  disks = disktile.describe,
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

  local value = tile.value
  local footHeight = height - chrome()

  local children = {
    title.draw(noctalia.tr(id), if hasDetail then { tile.detail :: UiNode } else {}, if hasDetail then nil else inner),
  }

  if value then
    local line = ui.row({ key = "value", height = style.text(VALUE), align = "center" }, {
      label.value(value, { fontSize = tokens.TYPE.header, fontWeight = "bold", color = tile.color }),
      ui.spacer({ flexGrow = 1 }),
      label.quiet(if hasDetail then tile.beside or "" else ""),
    })
    table.insert(children, line)
  else
    footHeight += style.text(VALUE) + style.SPACE.sm
  end

  table.insert(children, tile.foot(inner, footHeight))

  return style.card({ key = id, width = width, height = height, gap = style.SPACE.sm }, children)
end

return table.freeze(M)
