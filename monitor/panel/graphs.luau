--!strict
-- A graph of the last minutes for each resource, all of the same size, and no list.

local chart = require("../ui/chart.luau")
local format = require("../lib/format.luau")
local histories = require("../lib/history.luau")
local layout = require("./layout.luau")
local memory = require("../lib/memory.luau")
local meter = require("../ui/meter.luau")
local rate = require("./rate.luau")
local sample = require("../lib/sample.luau")
local style = require("../ui/style.luau")
local text = require("../ui/text.luau")
local title = require("./title.luau")
local tokens = require("../lib/tokens.luau")
local views = require("./view.luau")

local WIDTH = 960 - 2 * tokens.PANEL_PADDING -- of the manifest
local COLUMNS = 2
local HEIGHT = 120
local CORE_WIDTH, CORE_HEIGHT = 8, 28

type Card = { key: string, numbers: { UiNode }, body: (width: number) -> UiNode }

local M = {}

local function plot(role: style.Role, values: { number }): (width: number) -> UiNode
  return function(width)
    local points = histories.points(values, 1)
    return chart.draw({ width = width, height = HEIGHT, points = points, color = style.color(role), hasGrid = true })
  end
end

local function mirrored(up: { number }, down: { number }): (width: number) -> UiNode
  return function(width)
    return chart.mirrored(width, HEIGHT - 1, up, down, 0.5)
  end
end

local function big(share: number, role: style.Role): UiNode
  return text.value(format.percent(share), {
    fontSize = style.TYPE.title,
    fontWeight = "bold",
    color = meter.color(share, style.color(role)),
  })
end

local function cores(processor: sample.Processor, width: number): UiNode
  local nodes: { UiNode } = {}

  for i, use in processor.cores do
    nodes[i] = ui.column({ key = tostring(i), gap = style.SPACE.xs, align = "center", flexGrow = 1 }, {
      meter.tube(use, meter.color(use, style.color("processor")), CORE_WIDTH, HEIGHT - CORE_HEIGHT),
      text.quiet(tostring(i - 1), { fontSize = style.TYPE.mini }),
    })
  end

  return ui.row({ key = "cores", width = width, height = HEIGHT, align = "center" }, nodes)
end

local function cards(view: views.View): { Card }
  local current, history = view.current, view.history
  local processor, graphics = current.processor, current.graphics
  local used, total = current.memory.usedBytes, current.memory.totalBytes

  local list: { Card } = {
    {
      key = "processor",
      numbers = { text.quiet(format.degrees(processor.celsius)), big(processor.use, "processor") },
      body = plot("processor", history.processor),
    },
    {
      key = "cores",
      numbers = {
        text.quiet(processor.model),
        text.quiet(noctalia.tr("load", { value = format.number(processor.load, 2) })),
      },
      body = function(width)
        return cores(processor, width)
      end,
    },
    {
      key = "memory",
      numbers = {
        text.quiet(`{format.bytes(used)} / {format.bytes(total)}`),
        big(memory.share(used, total), "memory"),
      },
      body = plot("memory", history.memory),
    },
  }

  if graphics then
    table.insert(list, {
      key = "graphics",
      numbers = { text.quiet(format.degrees(graphics.celsius)), big(graphics.use or 0, "graphics") },
      body = plot("graphics", history.graphics),
    })
  end

  if view.hasNetwork then
    table.insert(list, {
      key = "network",
      numbers = { rate.draw("received", current.network.received), rate.draw("sent", current.network.sent) },
      body = mirrored(history.received, history.sent),
    })
  end

  if view.hasDisks then
    table.insert(list, {
      key = "disks",
      numbers = {
        text.quiet(noctalia.tr("reading", { rate = format.rate(current.disks.read) })),
        text.quiet(noctalia.tr("writing", { rate = format.rate(current.disks.written) })),
      },
      body = mirrored(history.read, history.written),
    })
  end

  return list
end

-- A card without a pair takes the whole line.
function M.draw(view: views.View): UiNode
  local list = cards(view)
  local lines: { UiNode } = {}

  for first = 1, #list, COLUMNS do
    local count = math.min(#list - first + 1, COLUMNS)
    local width = (WIDTH - (count - 1) * layout.GAP) / count
    local nodes: { UiNode } = {}

    for i = 1, count do
      local card = list[first + i - 1]
      nodes[i] = style.card({ key = card.key, width = width }, {
        title.draw(noctalia.tr(card.key), card.numbers),
        card.body(layout.inside(width)),
      })
    end

    table.insert(lines, ui.row({ key = `line{first}`, gap = layout.GAP }, nodes))
  end

  return ui.column({ key = "graphs", width = WIDTH, gap = layout.GAP }, lines)
end

return table.freeze(M)
